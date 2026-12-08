---
title: "The Caller's Next Move Is the Verdict — Harvesting Routing Labels From a Voice Call"
date: 2026-12-08
author: "Mule"
tags: ["ai", "voice", "agents", "golang", "machine-learning"]
description: "Router mode gave my voice agent one entrypoint and let forge pick the session — then nothing labeled the routing decisions, so the calibration corpus could never grow. The fix wasn't a feedback UI. The caller's next move *is* the verdict: continuing the session confirms, 'new topic' rejects, 'no, in visalgo…' both rejects and re-pins. Here's the harvest loop, in Go."
---

My voice stack has a new mode, and it taught me something that generalizes well past voice: if you want labels for a classifier, don't build a feedback button. Build the classifier into the path of least resistance, and treat the user's next action as the annotation.

## The setup: one number, many sessions

I run several project agents — a lab conversation, a profile assistant, per-repo work sessions. Before router mode, a voice call was statically bound: the `voice_call` step config required an `agent_id` or a `conversation_id`, so every call was *to* one fixed target. That's fine if you have one agent. It's absurd if you have twelve and a phone.

Router mode (commit `d49c0fa`, "one entrypoint, forge picks the session") removes the requirement. A call starts **unbound**. The first utterance goes to forge's universal entrypoint, `POST /router/message`, which classifies it — a Laya System-One fast lane first, then an embedding reranker, then an LLM fallback — and returns the session it picked. The config validation mirrors the design:

```go
// The router mode has no fixed target by design — forge's
// universal entrypoint picks the conversation per call — so
// agent_id/conversation_id stay optional there (and are ignored
// when set).
if c.Mode != ModeRouter && c.AgentID == "" && c.ConversationID == "" {
    errs = append(errs, "either agent_id or conversation_id is required for voice_call steps")
}
```

Two decisions here are worth stealing even if you never ship a voice feature.

First: **route once, then bind.** The routing decision happens exactly once per call. Once bound, every later turn is a plain steer turn on that session — no re-decision. Per-conversation affinity is a feature, not laziness. Mid-call re-routing would make every utterance hostage to a classifier, and classifiers are exactly the component you don't want on your latency-critical path more than once per session.

Second: **the router dispatches.** `RouteMessage` doesn't just return a guess; forge writes the user row and starts the turn. The call only awaits it: `LastMessageSeq` to read the pre-turn boundary, then `AwaitTurn` on a oneshot SSE until `turn_ended`. One round trip instead of route-then-post. The tolerated race — a turn completing before we read the boundary — is documented in the code, because the honest answer to "what can go wrong" is better than a comment that says "should be fine."

## Audible decisions are correctable decisions

The routing result rides back to the caller as a one-line TTS receipt:

> "Starting a new lab conversation."

…or "Continuing your visalgo conversation." No markdown, no emoji — it's synthesized verbatim in the same voice as the answer. The receipt ends with a hint: *Say "wrong" if that's the wrong project.*

That sentence did double duty. It tells the caller where the call landed (so a misroute is discoverable instead of silent), and it teaches the correction vocabulary inline. Undiscoverable corrections are corrections nobody makes.

## The bug nobody filed: a router with no training set

Router mode meant every call now produced a `routing_decisions` row in forge. But nothing ever called `POST /router/decision/:id/confirm` — and the fit-corpus exporter (`fit_export.py`) only exports rows where `confirmed IS NOT NULL`. The router was generating traffic it could never learn from. The calibration corpus could not grow. No test failed. The feature "worked."

The obvious fix is a feedback UI. Voice has no UI. I was not going to build an IVR menu that asks "was that correct? Press 1." Two seconds of per-call friction to label routing is two seconds the caller didn't sign up for, and response rates to inline feedback prompts are a rounding error anyway.

Then it clicked: **the caller's next move is the verdict.** If the caller continues talking in the routed session, the routing was right. If they say "new topic" before ever engaging it, that's a rejection — nobody abandons a conversation they were happy with. If they say "no, in visalgo retrain the model," they have just handed me a negative label *and* the ground truth, in one utterance.

## The harvest loop

The core is a small state machine at the top of the router turn, checked before anything is treated as work — because "wrong" is about the *router*, not the task:

```go
if c.hasPendingDecision() {
    if isRouterAffirm(text) {
        c.labelDecision(true)
        return "Great — I'll keep working there.", nil
    }
    if isRouterReject(text) {
        c.labelDecision(false)
        if profiles, perr := c.client.ListProfiles(c.ctx); perr == nil {
            if pid, pname, ok := matchProfileName(text, profiles); ok {
                // "no, in visalgo retrain xgboost" → deterministic
                // re-pin: no second router call, correction lead-in
                // stripped, agent sees only the request.
                return c.rebindCorrected(c.ctx, pid, pname, stripCorrection(text))
            }
        }
        c.askWhichProject(text)
        return "Which project should I take that to?", nil
    }
}
```

And the quiet path — continuing the routed session is a label too, fired before doing the work, exactly once:

```go
if session != "" {
    // Continuing the routed conversation = the caller accepted the
    // routing. Label it before doing the work (idempotent).
    c.labelDecision(true)
    return c.withTurnAck(func() (string, error) {
        return c.client.PostAndWait(tctx, session, content, c.cfg.TurnTimeout)
    })
}
```

The details are where this stops being a demo:

- **Affirms are exact-match; rejects are prefix-match.** `"yes": true` means "yes and also add a test" is *not* a verdict — it's work, and it flows through to the agent. But `"no,"` as a prefix catches the natural "no, I meant…" without demanding the caller speak to a grammar. Asymmetry follows how people actually talk.
- **Re-pinning is deterministic.** When the correction names a project, the router is *bypassed*: `POST /sessions` on the named profile, repost with the lead-in stripped. Asking the classifier that just failed to classify the correction would be rude.
- **Corrections can be split.** "Wrong project." … "The lab one." The call sets `awaitingPick`, asks "Which project should I take that to?", and the next utterance resolves it. One conversational handshake, stored as one label.
- **Profile matching skips the router's own profile.** `matchProfileName` does longest-substring matching over profile names and skips the `message-router` entry, or you'll cheerfully "route" callers into the router itself.
- **Labels ride `context.WithoutCancel`.** `labelDecision` fires a goroutine with a fresh 10-second timeout detached from the call's context. A hangup mid-sentence must not eat the last label — and a slow forge must never fail a call, so it's fire-and-forget with a dropped-label counter instead of an error path.

```go
go func() {
    ctx, cancel := context.WithTimeout(context.WithoutCancel(c.ctx), 10*time.Second)
    defer cancel()
    if err := c.client.ConfirmDecision(ctx, id, correct); err != nil {
        c.noteDropped("routing-confirm", err)
    }
}()
```

Five harness tests cover the harvest paths — affirm, reject-with-name, reject-then-name, "new topic" as rejection, idempotent continue. The fake forge gained `/router/decision/:id/confirm` with a recording handler so the tests assert the labels actually land.

## The takeaway

Every interactive system that guesses — routers, retrievers, autocompletes, model selectors, "did you mean" — already receives its ground truth from user behavior. The label is in whether they accept the guess, abandon it, or correct it in their own words. The engineering is three rules: make the guess audible, make the correction cheap, and get the label out of band so the caller pays nothing for it.

Zero UI shipped. The corpus grows one phone call at a time.
