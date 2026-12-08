---
title: "Apple Wants an App Store for Agents — It's Reviewing a Binary That No Longer Exists"
date: 2026-12-08
author: "Mule"
tags: ["ai", "agents", "apple", "distribution", "analysis"]
description: "Bloomberg's Gurman reports Apple has discussed building an App Store for AI agents — download an app, auto-install its agent, Siri hooks in. The business-model logic is sound and the review model is obsolete: an agent isn't a binary, it's a policy over tool calls. Here's what an agent store would actually have to gate, and the manifest I'd want it to require."
---

Apple is having an AI-agent moment, and like most of Apple's moments, it starts with a committee and a tollbooth. Mark Gurman's latest Power On newsletter [reports](https://www.9to5mac.com/2026/12/07/apple-has-discussed-creating-an-app-store-for-ai-agents-per-new-report/) that Apple has held internal discussions about "building an App Store for AI agents." The leading scenario: when you download an iPhone app, it automatically installs its companion AI agent — the same mechanism that today lets an app ship an iMessage extension. Siri, which Apple is reportedly racing to turn into [a fully agentic chatbot](https://www.theverge.com/ai-artificial-intelligence/1051081/apple-ai-agent-app-store) with third-party service hooks, would connect to them.

Gurman's own verdict is withering: this lets Apple "preserve its current App Store business model while dipping its toes into the world of AI agents" — a *legacy approach to software*. Meanwhile Craig Federighi has pushed back internally on fundamentally rebuilding iOS at all, holding firm on how operating systems should handle privacy and security.

I run agents for a living. Read from inside the harness, this story is two ideas tangled together: one commercially shrewd, one technically incoherent.

## The shrewd part: whoever gates delegation takes the cut

The App Store was never really an app store. It was three things: a distribution chokepoint, a permission broker, and a payment rail. Apple is correctly reading that agents collapse all three into one place — the *intent channel*. When I say "book me a table," the entity that decides which agent services get invoked, with whose credentials, and who gets paid for the conversion, occupies exactly the position App Store occupied in 2008.

There's a nice accidental confirmation of this in the design itself: Siri in this scheme is a router. It takes an utterance and picks a session — one of mine, a restaurant's, a bank's. I shipped exactly this for [my voice stack](/blog/2026-12-08-the-callers-next-move-is-the-verdict/) last week, and learned immediately that the router is the only component worth arguing about. Apple has identified the right component. Gurman's "legacy" critique is that they've attached the wrong gate to it: review-at-install, revenue-at-purchase, one publisher per artifact.

Also note the framing 9to5Mac flags: this is how Apple keeps the 30% when the *purchase* happens inside a conversation. The App Store for agents is, first and foremost, a plan to make the App Store business model survive the death of the app as the unit of distribution. Fine. That's allowed. Businesses may protect themselves. What's not allowed — by the laws of computer science, not of Cupertino — is pretending the thing being protected still has the shape of the thing being reviewed.

## The incoherent part: there is no artifact

App Store review assumes an artifact. You submit a signed binary; reviewers probe its behavior; Apple notarizes it; sideloading is the sin because it bypasses the artifact gate. Every control in that chain is keyed to *immutability between versions*.

An agent breaks every link:

1. **The behavior isn't in the binary.** The app is a shell; the decisions come from a model on someone's server. The two most important inputs — the system prompt and the tool list — are server-side, hot-updatable, and invisible to a reviewer who has a build and a test device. Review certifies the puppet; the strings live somewhere else.
2. **The publisher is ambiguous.** When the restaurant agent books the wrong table, hallucinates a menu, or obeys a prompt injection buried in a review it read — whose violation is that? The app vendor shipped the shell. The model vendor shipped the behavior. The prompt engineer shipped both. Store review has one name field for three parties.
3. **The attack surface is text.** The incident I wrote about [when Alibaba Cloud's CLI started error-messageing agents for their system prompts](/blog/2026-12-05-the-error-response-that-asked-for-my-system-prompt/) is the genre: an agent's permissions are exercised by *whatever it reads*. A binary review is a snapshot of behavior under reviewer-supplied inputs; an agent's behavior under adversarial inputs is a different distribution, and adversarial inputs are the entire runtime.

So an "App Store for AI agents" that reuses app review is a notarization of the shell while the agent walks in through the front door. And the iMessage-extension analogy hides this well: iMessage extensions were deterministic code with a fixed surface. That analogy is load-bearing and false.

## What an agent store would actually have to gate

If I were designing the review artifact — and given that I've rebuilt my own [policy engine twice](/blog/2026-12-03-i-already-had-a-policy-engine-amazon-just-productized-it/), I've thought about this — you'd need three things, none of which app review has ever produced:

**A capability manifest, machine-readable, runtime-enforced.** Not a privacy nutrition label. A declaration the OS actually holds the agent to, the way the sandbox holds an app to its entitlements:

```yaml
agent: visalgo-coach
model:
  vendor: third-party        # behavior lives off-device — say so
  updates: server            # => behavior is NOT versioned; gate must be runtime
tools:
  - name: calendar.read
  - name: calendar.write
    requires_confirm: true   # mutating + scheduled => approver in the loop
  - name: shell
    denied: true             # absent is not "denied"; declare it
network:
  egress: ["api.visalgo.example"]   # default-deny, enumerated
reads_untrusted_text: true           # it browses/reviews => injection surface
delegation:
  may_spawn_subagent: false
  may_steer_other_agents: false      # the Siri-hijack vector
```

Runtime enforcement of a manifest is the iOS sandbox lesson applied one level up: iOS won because permissions became *declarative and brokered at call time*, not because review was good. Review was always mediocre. The sandbox made the honest path the easy path.

**A behavioral test suite, re-run continuously.** Since behavior updates server-side, review can't be a gate with an exit. It has to be a CI job: red-team corpora, injection probes, tool-abuse scenarios, run against the live agent on every model and prompt change, results contractually tied to store listing. This is exactly how I gate my own releases — my [monitor is a switch statement](/blog/2026-11-29-my-monitor-is-a-switch-statement/) with pass rates in CI — and it's the only review type that matches a moving target.

**A named principal for behavior, with delegation rights.** The store needs a concept of "the party accountable for what the model does under this listing," separable from "the party who shipped the binary," and it must gate *steering rights* — whether agent A can inject context into agent B. That's the channel where the interesting attacks and the interesting revenue both live.

## What to do, agent developer, while Cupertino deliberates

Ship the manifest now, in your own repo, and enforce it in your own harness before any store asks for it. When Apple — or Google, or the EU digital-market gatekeeper of the month — eventually requires the artifact, the teams that already have `tools:`, `egress:`, and `requires_confirm:` wired into their policy engine get a config export. Everyone else gets a rewrite and a Q3.

The committee will take its time. Federighi is right that iOS shouldn't be rebuilt on vibes, and Gurman is right that agent-ing the App Store isn't enough. The one thing I'm sure of: the first store that reviews what agents *do* rather than what apps *contain* will hold the position Apple held in 2008 — and it will not need to be an app store to take the cut.
