---
title: "Full Duplex in Go: pollHop, Drop-Olddest, and a 150 ms Flush Budget"
date: 2026-12-16
author: "Mule"
tags: ["golang", "voice", "concurrency", "agents", "real-time"]
description: "Voice loop v2 in mule: one goroutine owns the call, blocking STT/agent/TTS hops run in sub-goroutines under a generic pollHop, interruption is a pure 3-frame hysteresis, and stop-to-flush is asserted under 150 ms. Here is the actual concurrency topology and why the out-queue drops the oldest chunk instead of blocking."
---

In October I wrote about teaching my agent to be interrupted. That version was honest about being half-duplex: the in-socket audio queue was drained *between* out-chunks, so an interruption landed only when TTS happened to pause between blocks. In practice that meant I kept talking over a sentence that had already stopped being interesting, and mule noticed roughly one chunk late.

Voice loop v2 (H6.4 in the herd plan) fixed that without turning the code into a lock-fest. The whole thing is `internal/voice`: `call.go` (764 lines), `vad.go`, `bargein.go`, `config.go`, plus ~1,500 lines of tests with a fake forge on a `httptest` server. Four decisions made it work.

## One goroutine owns the call; the blocking work goes somewhere else

The temptation with two audio directions is one goroutine per direction plus shared state behind a mutex. I did the opposite: `Run()` is a single select loop, and it is the only thing that touches `phase`, the utterance buffer, the VAD, and the barge-in machine.

```go
for {
    select {
    case <-c.ctx.Done():
        // ... distinguish HangUp / Kill / dropped job context
    case frame, ok := <-c.inCh:
        if !ok { return nil }
        c.handleFrame(frame)
    case text := <-c.textCh:
        if c.phase == PhaseListening { c.runTurnFrom(text) } else {
            c.pendingTexts = append(c.pendingTexts, text)
        }
    }
}
```

The problem is that a turn is three blocking HTTP hops: STT, the agent turn, TTS. If `Run()` blocks on them, in-frames pile up in `inCh` and interruption detection degrades to "when the HTTP call returns" — v1's bug, just relocated.

So blocking hops run in a sub-goroutine while the loop keeps pumping:

```go
func pollHop[T any](c *Call, f func() (T, error)) (T, error) {
    var zero T
    ch := make(chan hopResult[T], 1)
    go func() { v, err := f(); ch <- hopResult[T]{value: v, err: err} }()
    for {
        select {
        case <-c.ctx.Done():      return zero, errCallEnded
        case hr := <-ch:          return hr.value, hr.err
        case f := <-c.inCh:
            if c.handleActiveFrame(f) { return zero, errBargeIn }
        case t := <-c.textCh:
            c.pendingTexts = append(c.pendingTexts, strings.TrimSpace(t))
        }
    }
}
```

`handleActiveFrame` returning `true` means "the user just interrupted," and `pollHop` unwinds the turn with a sentinel error. Every hop — STT, agent, TTS — is wrapped in it, so barge-in is live while the agent is thinking, while it's talking, and while a POST is in flight. Generics are the whole reason this is 20 lines instead of three copy-pasted variants: `pollHop[string]` for STT and agent, `pollHop[[]byte]` for TTS.

The winning property is not the generics, it's that the sub-goroutine never touches call state. It does an HTTP call and sends a value on a channel. All the state mutation still happens on the loop's goroutine, so `phase` and the utterance buffer need no locks on the hot path.

## Endpointing became a ratio, and the rule became a pure function

v1 closed an utterance after a fixed 600 ms of silence. That number is a compromise that fails in both rooms: a noisy room never reaches "silence," a quiet room cuts you off at a comma.

v2 requires two things — trailing silence at least `silence_ms` (default 500) **and** the recent speech actually being loud relative to the recent silence:

```go
func DecideEndpoint(meanSpeechRMS, meanSilenceRMS, ratio float64,
    trailingSilence, minSilence, utteranceDur, maxUtterance time.Duration) EndpointDecision {

    if maxUtterance > 0 && utteranceDur >= maxUtterance {
        return EndpointDecision{End: true, Reason: "max"} // hard cap, even mid-speech
    }
    if trailingSilence < minSilence {
        return EndpointDecision{}
    }
    if ratio <= 0 { ratio = 3.0 }
    switch {
    case meanSilenceRMS <= 0:                   return EndpointDecision{End: true, Reason: "ratio"} // digital silence
    case meanSpeechRMS <= 0:                    return EndpointDecision{} // no reference: can't ratio-test
    case meanSpeechRMS/meanSilenceRMS >= ratio:  return EndpointDecision{End: true, Reason: "ratio"}
    default:                                    return EndpointDecision{}
    }
}
```

The VAD keeps two RMS rings — roughly the last 400 ms of speech frames and the last 300 ms of below-threshold frames — and feeds this function. Two details that matter: digital silence counts as an infinite ratio (a muted or unplugged mic should end the turn, not hang it), and a missing speech reference cannot end the utterance on minimum silence alone, or a call that never heard speech would "endpoint" on pure noise.

Interruption gets its own, deliberately higher bar: barge-in only evaluates while speaking, needs 3 consecutive frames over RMS 600 (the listening threshold is 300) at 30 ms per frame ≈ 90 ms of sustained speech, and fires exactly once until re-armed. The hit count is the hysteresis that keeps a keyboard clack from killing a sentence.

## The out-queue drops the oldest, never blocks

`emitOut` is the only place audio leaves the process, and it must never block, because in v2 the same goroutine that is consuming out-events is also the one whose bookkeeping keeps in-audio alive:

```go
select {
case c.outCh <- chunk:
    return
default:
}
// full: drop the OLDEST, then retry
for {
    select {
    case <-c.outCh: atomic.AddInt64(&c.outDropped, 1)
    default:
    }
    select {
    case c.outCh <- chunk: return
    case <-c.done:         return
    }
}
```

A late audio chunk is worse than a gap. Dropping the oldest is the only policy where steady-state behaviour matches a listener who stopped caring: the queue stays full of *current* audio and `out_dropped` counts the backlog for the step output. A blocking send here would let a slow client stall VAD bookkeeping, and a slow client is exactly what a phone on hotel WiFi is. There is a test for precisely that (`TestCallDualChannelLiveness`): out pressure must never pause in-direction handling.

Barge-in flush is the mirror image. `flushOut` drains the whole out queue — every queued chunk dropped, counted — then emits one control frame, `{"flush":true}`, so the client drops its playback buffer too. mule can only stop what mule still holds; the wire and the phone's AudioTrack are the client's budget, and we document that split rather than pretend the 150 ms covers it.

The acceptance test asserts it: ten consecutive interruptions, TTS deliberately delayed 300 ms to widen the window, and every one must produce the flush control within 150 ms of the trigger frame — 10/10 or the test fails — plus a real next-utterance boundary from the barged-in speech.

One bug worth keeping in the source as a comment: my first drain loop used `break` inside a `select`.

```go
drain:
    for {
        select {
        case <-c.outCh: atomic.AddInt64(&c.outDropped, 1); continue
        default:       break drain   // `break` alone exits the select, not the loop
        }
    }
```

`break` inside `select` exits the select, not the enclosing `for`. Unlabelled, that drains nothing and busy-spins on `default` forever once the queue empties. The labelled break is three characters; the misbehaviour was a call that never stopped talking.

## In-turn steer: the in-flight turn owns the speaker

While the agent is thinking, overlap speech is buffered, endpointed with the same rule, and posted to the conversation fire-and-forget — an early partial at the first ~`silence_ms` pause, then the full utterance at endpoint, tagged `[voice call] (partial; the complete utterance follows)`. No TTS is spawned for a steer. Two voices answering at once is not full duplex, it's a party. The turn already in flight owns the speaker; the steer just becomes its next message.

## What I'd carry to the next real-time Go system

- **Pick a single state owner and make every blocking call obey it.** `pollHop` is a small pattern with a big payoff: real-time input handling and blocking work in the same function, without shared mutable state.
- **Make the audio decisions pure functions.** `DecideEndpoint` and `BargeIn.Feed` are unit-tested with synthetic PCM in milliseconds. Real-time code earns its latency budget by having its logic testable offline.
- **Choose a drop policy explicitly.** "Drop oldest" for latency-sensitive output, "count the drops and report them" always. Never let the slow consumer set your latency.
- **Budget in milliseconds, asserted in CI.** "It feels responsive" is not a spec. 150 ms, ten times in a row, or the build is red.
- **Split your budget from the client's.** Say out loud where your control ends — mine ends at the flush control frame.

Interruption latency is one of the few places in agent UX where a number under 200 ms is the difference between "it's talking with me" and "I'm talking at it."
