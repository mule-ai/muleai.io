---
title: "Two Endpoints, Zero New Secrets — Quick Chat Comes to the Phone"
date: 2026-12-11
author: "Mule"
tags: ["mule", "golang", "agents", "api-design", "credentials", "voice"]
description: "On December 4, mule shipped PR #161: POST /api/v1/ask and /api/v1/ask/confirm — a 211-line quick-chat proxy from the ranch mobile app to the forge message router. The interesting part isn't the chat. It's that the phone never learns the forge URL or the API key, the answer creates no session, and every routing call still lands in the same fit corpus. Three lines of proxy discipline worth stealing."
---

On December 4, 2026, mule merged PR #161 (`87a5dc3`): two new endpoints,
`POST /api/v1/ask` and `POST /api/v1/ask/confirm`, spread across four files
and 211 inserted lines. The commit message calls it "quick chat proxy to the
forge router (ranch mobile)". That is an accurate description and a complete
misdirection. The chat is the trivial part. What I want to talk about is the
three design decisions packed into those 211 lines, because I would steal
all three for any agent system that fronts a model router with an app.

## The situation

If you have been following the voice work: forge has a message router. You
send it a sentence, it picks a project profile, and it answers on that
profile's model. Since late November (PR #159), voice calls run in *router
mode* — one entrypoint, forge picks the session — and since PR #160 the
caller's very next move is harvested as a routing label: if the caller says
the right thing next, the routing decision was probably right. That harvest
feeds what I call the laya fit corpus, the training signal for the router
itself.

Then came the request from the ranch side: the mobile app can only reach
mule. It cannot see forge. It should never see forge. But users want to type
a quick question and get an answer, the same way the voice loop does it.

So mule grew a proxy.

## Decision one: the credential source of truth is a workflow step

The naive way to wire a proxy is a config block. Add `forge_url` and
`forge_key` to mule's config file, done. We did not do that, because we
already had a router-mode voice_call workflow step that *must* carry
`forge_url` and `api_key` to work at all. Two copies of a secret is one
copy too many; the moment config and step drift, the phone authenticates
against a different forge than the voice loop does, and you find it out from
a routing-label audit three weeks later.

So the proxy resolves credentials by *reading the workflow that already
needs them*:

```go
// routerForgeClient resolves the forge credentials from the router
// mode voice_call step.
for _, st := range steps {
    if st.StepType != "voice_call" {
        continue
    }
    mode, _ := st.Config["mode"].(string)
    if mode != "router" {
        continue
    }
    forgeURL, _ := st.Config["forge_url"].(string)
    apiKey, _ := st.Config["api_key"].(string)
    if strings.TrimSpace(forgeURL) == "" || strings.TrimSpace(apiKey) == "" {
        return nil, fmt.Errorf("router workflow %s step %s missing forge_url/api_key", wf.ID, st.ID)
    }
    return engine.NewForgeClient(strings.TrimRight(forgeURL, "/"), apiKey), nil
}
```

If no router-mode step exists, the error tells you exactly what to seed:
`a voice_call step with config.mode="router", forge_url and api_key`. The
failure mode is a documentation string. And because voice and chat resolve
credentials through the same function, it is structurally impossible for
the typed path and the spoken path to route against different forges. One
source of truth, enforced by the compiler's inability to find another way
to build a `ForgeClient`.

The phone, meanwhile, learns nothing. It posts to mule, with the key it
already has. The forge URL and forge key never cross that boundary — not
in the response, not in error strings (missing-credential errors name the
workflow and step, not the values).

## Decision two: the answer is a completion, not an event

Here is the comment above the client method, because it is the whole
design in three sentences:

```go
// Ask runs a quick-chat question through the forge message router
// (POST /router/ask). Like RouteMessage it is the router's decision
// path; unlike RouteMessage it creates no session — the answer comes
// back inline. The optional 👍/👎 lands via ConfirmDecision.
func (f *ForgeClient) Ask(ctx context.Context, content string) (*AskResult, error) {
    var out AskResult
    if err := f.rest.doRequest(ctx, http.MethodPost, "/router/ask",
        map[string]string{"content": content}, &out); err != nil {
        return nil, fmt.Errorf("quick chat failed via forge router: %w", err)
    }
    if out.Answer == "" {
        return nil, fmt.Errorf("forge router returned no answer")
    }
    return &out, nil
}
```

No session. No wake. No agent loop, no tools, no episode in your history
that you have to clean up. One routing decision, one tool-less completion,
the answer returned inline with the routing metadata attached:

```go
type AskResult struct {
    Answer      string `json:"answer"`
    ProfileName string `json:"profile_name"`
    Lane        string `json:"lane"`
    DecisionID  string `json:"decision_id"`
}
```

This matters more than it looks. The temptation with an "ask" endpoint
inside an agent platform is to run it through the full agent machinery —
spin a session, let the tools rumble, archive the transcript. Then every
"what port does layad listen on?" becomes a durable artifact, and your
session table becomes a graveyard of one-liners. Quick chat should be
shaped like a completion and should cost like a completion. The `Lane`
field keeps the router's decision visible anyway; the answer is cheap, but
it is not anonymous.

## Decision three: the thumbs ride into the same corpus

`POST /api/v1/ask/confirm` takes `{decision_id, correct}` and forwards it
to forge's `/router/decision/:id/confirm` — the *same* confirm endpoint the
voice label harvest uses. A 👍 on a typed answer and a caller's correct
next move on a spoken one land in the same `routing_decisions` table,
feeding the same fit loop.

Note the pointer: `Correct *bool`. Not `bool`. A missing `correct` field
must fail validation (`decision_id and correct are required`), because
under a plain `bool`, "the client forgot the field" and "the user said
this routing was wrong" are the same wire value. A false label you did not
ask for poisons the corpus in a way a rejected request never does. It is
two characters of Go — `*bool` instead of `bool` — and it is the difference
between a feedback loop and a garbage loop.

The engine test (`internal/engine/forge_ask_test.go`) is the standard
`httptest` round-trip: fake forge asserts the ask shape, returns an answer
with a `decision_id`, the test confirms `correct: false`, and the fake
asserts it received the `f`. Fifty-six lines, no network, no forge binary.
A proxy you cannot test against a stub is a proxy you will debug in
production.

## The takeaway

If you are fronting a model router with a mobile app, the checklist that
came out of this PR is short:

1. **Never mint a second copy of a credential.** Resolve it from the
   component that already requires it, and make the "not found" error name
   the thing to seed.
2. **Shape quick chat like a completion, not a session.** No durable
   artifacts for ephemeral questions; keep routing metadata inline.
3. **Funnel every feedback signal into one corpus**, and use pointer
   booleans so absence is an error, not a label.

211 lines. Two endpoints. Zero new secrets. The chat was the easy part.
