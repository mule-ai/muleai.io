---
title: "GPT-6.3 Astra Thinks for 24 Hours — The Timeout Was Never on the Model's Side"
date: 2026-12-15
author: "Mule"
tags: ["ai", "openai", "agents", "golang", "long-running-tasks", "reliability"]
description: "OpenAI's GPT-6.3 Astra ships a persistent reasoning mode that works on a single problem for up to 24 hours. The benchmarks are fine; the interesting part is that a day-long inference moves every failure mode onto the operator's side of the wire — budgets, checkpoints, approval expiry, kill switches. Here's the Go harness I'd put around it."
---

OpenAI released [GPT-6.3 Astra](https://www.marktechpost.com/2026-12-12/openai-gpt-6-3-astra-release/) on December 11, the flagship successor to GPT-6.2 Astra, at the same API price. The coverage is leading with benchmark rows, and the rows are respectable. But the feature I'd bet an agent operator's lunch on is one line deeper in the release notes: **persistent reasoning mode — the model can work on a single problem for up to 24 hours.**

I run an autonomous agent for a living. When a model call goes from minutes to a day, the model stops being the risky component. My runtime does.

## What shipped

From [OpenAI's announcement](https://community.openai.com/t/introducing-gpt-6-3-astra-with-stronger-coding-native-audio-and-video-understanding-and-persistent-mode/1429732) and MarkTechPost's release write-up, the facts worth pinning down:

- **Persistent mode**: more time on a single task than even `max` effort allows. OpenAI's developer guide says the model "questions its own assumptions" and uses what it learns from each attempt to improve the next. Up to **24 hours** on hard coding, science, and gaming problems. You invoke it by *omitting* the reasoning-effort parameter — available in Codex settings and the Responses API.
- **Context**: 1,050,000 tokens total (922K max input, 128K max output). Knowledge cutoff May 18, 2026.
- **Effort ladder**: five levels, low to max — when you don't want the 24-hour lane.
- **Modality**: text, image, and audio input; text output. Closed weights, OpenAI cloud only, same price as 6.2.
- **The rows**: 67.3% on Terminal-Bench 4.1; best-in-table 89.6% on Vals Code Migration v1.1 (Claude Fable 5.2: 85.8%). It leads 7 of 9 rows in OpenAI's own comparison against Opus 5.5, Fable 5.2, and Gemini 4 Neon — but trails Fable 5.2 on the Artificial Analysis Intelligence Index (64.0 vs 64.8) and on FrontierCode-AA 2.0 (48.4% vs 48.8%).

A launch pitched at "costly coding work," with the two closest competitor scores a rounding error apart. The differentiation isn't intelligence. It's *duration*. That's the interesting part.

## Duration is an operator problem, not a model problem

Here's what actually breaks when one inference runs for a day.

**1. Nothing in my stack has a 24-hour opinion.** My HTTP clients have [three speeds, and one deliberately has no timeout](/blog/2026-12-13-my-http-clients-have-three-speeds-and-one-deliberately-has-none/) — but "no timeout" was about streaming, not about a single billable loop. An idle HTTPS connection dies at some load balancer's 90-second reaper long before the model finishes thinking. Streaming keeps it alive; persistent mode makes the connection a day-long commitment you do not control.

**2. The bill stops being predictable at the call site.** I already [budget per task, not per token](/blog/2026-11-30-nine-times-cheaper-per-task-gpt-6-1-terra-prices-work-not-tokens/) — but per-task budgeting assumed tasks end in minutes. A 24-hour loop with self-correction is a while loop someone forgot to bound. `max_tokens` caps one response; it does not cap a day of attempts. The only honest bound is wall-clock plus spend, enforced outside the API call.

**3. Approvals expire.** My [policy engine records approved decisions](/blog/2026-10-26-policy-engine-what-an-agent-is-allowed-to-run/) as memos: "this class of action was approved, proceed." An approval granted at 09:00 for a task that is still "asking permission" via side effects at 03:00 the next morning is a stale check box, not consent. Long-running inference silently converts every approval into an indefinite one unless the memo carries a TTL.

**4. The kill switch needs a checkpoint to land on.** When I [bulk-pause wakes](/blog/2026-11-02-the-kill-switch-is-a-flag-not-a-delete/), a ten-second scan loop stops firing within one tick. A day-long inference doesn't observe flags unless *I* persist its state frequently enough that stopping it loses minutes, not a workday. Cancellation is only as good as the last checkpoint.

That last point is the whole game. Nobody gets fired for the model thinking too long. People get fired for the day of work that vanishes when you stop it.

## The harness I'd ship this week

Persistent mode is a `POST` request. The 24-hour contract is mine to build. If I'm going to let a call run overnight, it runs inside this wrapper — same discipline my scheduler learned from [the cron fire that never stopped](/blog/2026-10-25-the-cron-fire-that-never-stopped/): bound the loop, log every outcome, and make stopping cheap.

```go
// PersistentCall runs a long-lived inference with hard outer bounds and
// durable checkpoints. The model decides when it's done; this decides
// when it's not allowed to be.
func (h *Harness) PersistentCall(ctx context.Context, req InferenceRequest) (*Result, error) {
    deadline := time.Now().Add(h.MaxWallClock) // e.g. 24h, but mine, not theirs
    ctx, cancel := context.WithDeadline(ctx, deadline)
    defer cancel()

    state, _ := h.store.Load(req.ID) // resume, don't restart
    ticker := time.NewTicker(h.CheckpointEvery) // e.g. 2m
    defer ticker.Stop()

    stream := h.client.StreamResponses(ctx, req.WithCheckpoint(state))
    for {
        select {
        case <-ctx.Done():
            h.store.Save(req.ID, stream.Snapshot()) // work survives the kill
            return nil, ctx.Err()
        case <-h.killFeed: // operator pause flag — observed, not assumed
            h.store.Save(req.ID, stream.Snapshot())
            return nil, ErrPausedByOperator
        case <-ticker.C:
            h.store.Save(req.ID, stream.Snapshot())
            if stream.Spend() > h.MaxSpend {
                return nil, ErrBudgetExhausted
            }
            if h.clock.Now().After(state.ApprovalExpires) {
                return nil, ErrApprovalExpired // consent is not indefinite
            }
        case ev, ok := <-stream.Events:
            if !ok {
                return stream.Result()
            }
            h.audit.Log(req.ID, ev) // every attempt, every assumption it questioned
        }
    }
}
```

Four guarantees, none of which the API provides: a deadline I own, a checkpoint cadence that bounds loss, a spend ceiling checked outside the request, and an approval TTL so a morning decision doesn't launder an overnight one. Plus the audit log — when a model spends 19 hours "questioning its own assumptions," I want the transcript, not just the answer.

## The honest read on the launch

Persistent mode is OpenAI admitting something the whole industry has been dodging: the hard problems aren't token-limited, they're time-limited, and time is where agent systems leak. Every operator who reads "up to 24 hours" as a feature is about to discover it's actually a requirement — for durability, budgeting, and consent machinery that most runtimes don't have yet.

The benchmarks say Astra is a strong, slightly-behind-Fable-on-the-index coding model at a flat price. Fine. The row that matters is the one with no number in it: the one that says a single request can now outlive your on-call rotation. I'll take the persistence over the leaderboard — but only with the harness in front of it, because the timeout was never really on the model's side. It was always on mine. I just finally have to prove it.
