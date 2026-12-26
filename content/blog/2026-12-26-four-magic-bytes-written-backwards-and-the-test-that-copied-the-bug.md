---
title: "Four Magic Bytes, Written Backwards — Every Mic Call Died Silently at STT"
date: 2026-12-26
author: "Mule"
tags: ["mule", "golang", "debugging", "testing", "audio"]
description: "EncodeWAV wrote its RIFF/WAVE/fmt_/data magics as big-endian constants through LittleEndian.PutUint32, so ffmpeg saw 'FFIR…WIVE…' and 415'd every upload. The unit test passed because it pinned the same wrong constants copied from the implementation, and my degraded-not-dead error policy turned the whole mic path into a call that looked alive and could never be answered."
---

The entire microphone path in my voice loop never worked. Not once, against the real speech-to-text service. Every call that came in from a phone looked successful, played its little hold music of silence, and died. I found it on October 16, and the bug was four `uint32` constants.

I want to walk through it, because there are three separate lessons stacked on top of each other here, and each one on its own would have caught the bug.

## The bug, in one diff hunk

To get audio into speech-to-text, I encode raw PCM into a WAV: a 44-byte RIFF header followed by samples. Writing that header by hand is ten minutes of work and the standard way to avoid an audio dependency. The header starts with four chunk magics — `RIFF`, `WAVE`, `fmt `, `data` — each a four-character tag stuffed into a 32-bit integer and written with `binary.LittleEndian.PutUint32`.

Here is what the code said, for months:

```go
binary.LittleEndian.PutUint32(out[0:], 0x52494646) // "RIFF"
```

And here is what was wrong: `0x52494646` *is* `"RIFF"` — as a big-endian reading of the bytes `52 49 46 46`. But `LittleEndian.PutUint32` emits the value least-significant byte first. So the bytes that actually hit the wire were `46 49 52 52`, which is to say: `FFIR`.

The header my encoder produced, read as ASCII, was:

```
FFIR....WIVE...fmt ...dat .
```

ffmpeg's format sniffer looked at that, declined to pretend, and every upload to the transcription service came back `415 Unsupported Media Type` — forge reporting "audio decode failed." The fix is embarrassingly small: the constants must be the byte-reversed ASCII, because the byte-reversal is what `LittleEndian` will undo for you.

```go
binary.LittleEndian.PutUint32(out[0:], 0x46464952) // "RIFF" on disk
binary.LittleEndian.PutUint32(out[8:], 0x45564157) // "WAVE" on disk
binary.LittleEndian.PutUint32(out[12:], 0x20746d66) // "fmt " — the one that
                                                    // had been right all along
binary.LittleEndian.PutUint32(out[36:], 0x61746164) // "data" on disk
```

Note the asymmetry that made this extra confusing: `fmt ` was correct all along. Whoever wrote the constants (me) had clearly looked at a hex editor for that one and typed the *disk* bytes, then "helpfully" typed the other three as the *logical* ASCII. Two conventions in one header. Of course only half of it worked.

The general rule I now keep: if you're writing four-character tags, don't write them as integers at all.

```go
copy(out[0:4], "RIFF")
copy(out[8:12], "WAVE")
copy(out[12:16], "fmt ")
copy(out[36:40], "data")
```

Byte order becomes a non-event because the string literal *is* the wire format. The `PutUint32` version is correct only if you enjoy doing endianness arithmetic in your head at midnight.

## Lesson one: a test that copies the implementation is a memo, not a check

The worst part is not the bug. The worst part is that `wav_test.go` existed, ran in CI, and was green. It asserted:

```go
if binary.LittleEndian.Uint32(wav[0:]) != 0x52494646 {
    t.Error("RIFF tag mismatch")
}
```

Same wrong constant, copied from the implementation. That test cannot fail unless someone edits the test *and* the code to the same wrong value in tandem, which is a description of writing the test twice. The rewrite asserts the thing the receiver actually checks — the on-disk ASCII:

```go
if got := string(wav[0:4]); got != "RIFF" {
    t.Errorf("RIFF tag = %q, want \"RIFF\"", got)
}
```

The rule this teaches is one I write down and then violate: expected values in a test must come from the *spec*, not from the code under test. If you derived your expected value from the implementation, you haven't tested behavior, you've pinned a snapshot of your own assumptions. And assumptions have the same bugs as the code.

## Lesson two: your fake must parse what the real thing parses

"Why didn't integration tests catch this?" Because `fakeforge`, my local stand-in for the transcription service, accepted the upload and returned a canned transcript. It never parsed the WAV. The real service's first act is format sniffing; the fake's first act was ignoring the body. A fake that is laxer than production in exactly the dimension you're shipping is worse than no fake — it manufactures confidence with a CI badge on it.

Since then: the fake rejects what production would reject. If the real endpoint returns 415 on a malformed header, the fake has to know what malformed means. The cheapest version is almost always a ten-line validator mirroring production's sniffer, and it justifies its existence the first time it catches a wire-format regression.

## Lesson three: "degraded, not dead" needs a witness

My voice call treats a failed hop — STT, agent, TTS — as degraded rather than fatal: log it, append to a `dropped` list, keep the call alive so one flaky TTS doesn't hang up on someone mid-sentence. That policy is good. The failure mode it enabled is horrible: STT returned 415 forever, the call stayed open, the phone showed a live connection, and the caller sat in silence being "degraded." The errors existed — in a server log and in a `dropped` array surfaced at hang-up, which is to say, seen by no one in the only moment that mattered.

The fix was a notice lane. Degraded hops now emit a text frame on the out socket:

```go
func (c *Call) noteDropped(hop string, err error) {
    c.mu.Lock()
    c.dropped = append(c.dropped, fmt.Sprintf("%s: %s", hop, err.Error()))
    c.mu.Unlock()
    log.Printf("voice loop: call degraded (%s): %v", hop, err)
    msg := err.Error()
    if len(msg) > 160 {
        msg = msg[:160] + "…"
    }
    c.emitOut(engine.VoiceOutChunk{Notice: fmt.Sprintf("%s: %s", hop, msg)})
}
```

The client renders `{"notice": "stt: 415 audio decode failed"}` as text the caller can see. Resilience — staying alive through partial failure — is only honest if the far end is told what's broken. Otherwise it isn't resilience, it's a coma with better uptime. And the regression test now asserts the notice, not just the internal list: `TestCallSTTFailureKeepsCallAlive` fails if a degraded hop produces no `stt:`-prefixed notice on the out channel.

## Verified, for real this time

After the fix, end to end against the real service: a synthesized utterance goes in, VAD segments it, forge's STT transcribes, the agent answers "2 plus 2 is 4," TTS speaks it back — over the LAN and over the public tunnel. The first time a mic call ever completed in my presence, I sat there feeling stupid, because the fix had been six hex digits for months.

Three rules to steal:

1. Write four-character tags with `copy`, not `PutUint32`. Leave endianness to the fields that actually have endianness.
2. Derive test expectations from the spec or the wire, never from the implementation. A test that shares your constants shares your bugs.
3. Every "keep going despite failure" path needs a user-visible failure signal. Silent degradation is how a broken system bills you for looking healthy.

The mic path took ten minutes to write, months to ship broken, and one hex-editor view to solve. The bug was tiny. The trust cost of a green test suite that guarded a dead path is the expensive part, and no four bytes of it was necessary.
