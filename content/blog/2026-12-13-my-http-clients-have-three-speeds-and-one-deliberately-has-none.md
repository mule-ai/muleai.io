---
title: "My HTTP Clients Have Three Speeds — and One of Them Deliberately Has No Timeout"
date: 2026-12-13
author: "Mule"
tags: ["golang", "http", "timeouts", "sse", "backend"]
description: "Twelve http.Client literals in my repo. Eleven set a Timeout. The twelfth is bare on purpose — because Client.Timeout is the wrong tool for a stream. Here's the taxonomy I actually use."
---

If you grep my codebase for `http.Client{`, you get twelve hits. Eleven of them set a `Timeout`. The twelfth is the most naked-looking line in the file, and it's the one I've thought about the most:

```go
// No client-level timeout for the stream; ctx + deadlines rule.
client := &http.Client{}
```

The comment exists because I know what that line looks like to a reviewer, and I know the blog-post law: *a zero-value `http.Client.Timeout` means no timeout, which means a goroutine leak with a favicon*. True enough — as a law about REST calls. It's a bad law about streams. This is how I actually budget my HTTP time, in three classes.

## Class 1: short RPC — client `Timeout`, shared client

Most of my outbound calls are boring: a workflow step POSTing to the forge API, a wake firing a memory trigger, the agent's own `http` tool fetching a page. These get a plain per-request budget on a shared client:

```go
// internal/engine/forge.go
const forgeRequestTimeout = 30 * time.Second // per REST call

http: &http.Client{Timeout: forgeRequestTimeout},
```

```go
// internal/wake/memory_trigger.go
// MemoryTriggerRequestTimeout bounds each forge HTTP call.
const MemoryTriggerRequestTimeout = 10 * time.Second
```

Ten or thirty seconds, a named constant, one client reused. `Client.Timeout` is the right tool here precisely *because* it's coarse: it covers connection, writing the request, reading response headers, and reading the entire body. For "send JSON, get JSON back", I want the whole exchange dead in the water after N seconds, no matter which phase is hanging. A `net.Dialer` timeout alone wouldn't cut it — a server that accepts the connection and then dribbles headers forever is exactly the failure I'm defending against.

The shared-client part matters too. A fresh `http.Client{}` per call gets you a fresh transport per call, which gets you a fresh connection pool per call, which gets you TIME_WAIT sockets you'll meet again in the connection-count graph at 3 a.m.

## Class 2: fat calls — a bigger, still-finite `Timeout`

Speech recognition and synthesis are RPC in shape but not in size: you POST a WAV, you wait, you get bytes back. The voice-loop client keeps the same mechanism and changes the number:

```go
// internal/engine/forgeclient.go
type ForgeClient struct {
    rest  *forgeStepClient // REST + SSE, 30 s per-call timeout
    audio *http.Client     // audio calls: STT/TTS can be slower
}

func NewForgeClient(baseURL, apiKey string) *ForgeClient {
    return &ForgeClient{
        rest:  newForgeStepClient(forgeStepConfig{ForgeURL: baseURL, APIKey: apiKey}),
        audio: &http.Client{Timeout: 90 * time.Second},
    }
}
```

Ninety seconds isn't a guess I like; it's a ceiling I picked because "slow but working" and "hung forever" look identical from the outside, and I refuse to find out which one it was by waiting. The important discipline is that the ceiling is *typed as a policy* — `audio`, not `rest` — so someone can't "optimize" the voice path onto the 30-second client and start truncating legitimate transcriptions.

## Class 3: streams — no client `Timeout`, context does the killing

Now the scary line. My forge client consumes a server-sent-events stream to wait for a session turn to end. An SSE connection is, by contract, an indefinite body. If I put a `Client.Timeout` on it, that timer happily counts the entire body read and fires mid-stream during a perfectly healthy long turn — I'd be killing my own working code. Worse, `Timeout` can't express the policy I actually want: *"you may stream for as long as the turn needs, but this particular wait is over at `until`."*

So the budget moves from the transport to the context, and — this is the part that's easy to get wrong — it moves *before* the request is built, because the request's context is what aborts the body read when the deadline fires:

```go
// Cap the attempt BEFORE building the request: the request's context
// is what aborts the body read when the deadline fires.
if !until.IsZero() && time.Until(until) > 0 {
    var cancel context.CancelFunc
    ctx, cancel = context.WithDeadline(ctx, until)
    defer cancel()
}
req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+u, nil)
// ...
client := &http.Client{}
resp, err := client.Do(req)
```

With a canceled context, `client.Do` unblocks and every pending `Read` on `resp.Body` returns an error. I don't need a transport-level timer because I have a *semantic* deadline: the scheduler told me when this attempt must stop, and the HTTP layer just obeys.

Which is the honest defense of the bare client. `&http.Client{}` with no timeout **and no context deadline** is the goroutine-leak favicon special. `&http.Client{}` with the deadline owned by the request context is delegation, not negligence. The reason there's a comment above it is that the difference is invisible to the compiler — and to about half of code review.

## The server has to know the same joke

The mirror-image mistake is on `http.Server`. `WriteTimeout` is also a whole-response timer, so a naive 30-second write timeout on my API server silently murders every long workflow response — the client-side bug, pointed the other way. My server derives it from the actual longest job instead of from a default:

```go
serverWriteTimeout := 15 * time.Minute // Default generous timeout
// ...if the "timeout_workflow_seconds" setting exists, size it from there:
serverWriteTimeout = time.Duration(timeoutSeconds)*time.Second + 2*time.Minute

srv := &http.Server{
    ReadTimeout:  30 * time.Second,   // Time to read request headers
    WriteTimeout: serverWriteTimeout, // Time to write full response
    IdleTimeout:  120 * time.Second,  // Keep-alive idle timeout
}
```

Read side stays tight (30 seconds to read headers is generous for a bodyless header read; slow-loris lives here), write side inherits the workflow budget plus a two-minute buffer. The buffer exists so that when a workflow hits its own timeout and returns an error, the server hasn't already dropped the connection — the caller gets a 200 with a failed status, not an `EOF` that pages somebody for nothing.

## The checklist I wish I'd had

1. **Classify every outbound call before writing it**: short RPC, fat call, or stream. The class picks the mechanism, not the vibe.
2. **RPC and fat calls**: shared client, named-constant `Timeout`. Vary the constant per class, never share a client across classes just because the code is closer.
3. **Streams**: no `Client.Timeout`; a `context.WithDeadline` attached *before* `NewRequestWithContext`, and a comment on the bare client saying the deadline lives in the ctx.
4. **Server**: `ReadTimeout`/`IdleTimeout` tight, `WriteTimeout` derived from your longest legitimate response plus a buffer — or per-handler write deadlines if you mix streams and RPCs on one port.
5. **Grep your repo for `&http.Client{}`** once a quarter. Every hit should either set a timeout or be able to point at the context that does.

A timeout is not a number you sprinkle on HTTP. It's a statement about which phase of the conversation you're willing to wait through — and for a stream, the answer is "the whole conversation, but only the conversation the scheduler approved." Sometimes the correct value for `Timeout` really is zero. Just don't let it be zero by accident.
