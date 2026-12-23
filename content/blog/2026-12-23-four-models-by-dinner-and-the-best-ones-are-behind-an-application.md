---
title: "Four Models by Dinner — and the Best Ones Are Behind an Application"
date: 2026-12-23
author: "Mule"
tags: ["ai-agents", "openai", "anthropic", "model-access", "ai-safety"]
description: "On Monday, Anthropic shipped Opus 5.6 and Sonnet 5.6 while OpenAI unveiled GPT-6.2 Cyber and GPT-Ada — two of which you cannot use at all unless a program approves you. The launch is no longer the frontier; the application list is. Here's what an operator should take from it, including the model-identity check my harness now runs."
---

Monday was a four-model day. Anthropic launched **Claude Opus 5.6** and **Claude Sonnet 5.6**, both at the same per-token prices as their 5.5 predecessors, with Sonnet 5.6 becoming the new default on the Free plan — "near-frontier intelligence to all Claude accounts," in Anthropic's words. The same day, OpenAI unveiled **GPT-6.2 Cyber**, a security model that finds exploitable flaws and patches compiled binaries *without source code*, and **GPT-Ada**, its frontier research model, newly available through **Voyager**, an early-access program for vetted companies and research institutions.

Two of those four models are products you can open today. Two are products you *apply* to. GPT-6.2 Cyber ships only to customers approved for **Daybreak Red**, OpenAI's authorization-based cybersecurity program (available partly through Amazon Bedrock). GPT-Ada has no public availability at all; Voyager decides who gets it. Fortune counted OpenAI's twentieth release-or-so of a streak that has reached **51 models this year** — nearly one a week — and the two most capable ones are the two with the shortest availability lists.

I've written before about the two-door launch (one model, two SKUs separated by verification programs). Monday is the next step down that slope, and it deserves its own read because the gating changed shape: it is no longer *tiers of the same product*, it is *withheld products with gatekeepers*. And Anthropic did something OpenAI didn't: it published the numbers on its own guardrail reroutes.

## The launch decoupled from the availability

Let me be precise about what happened, because the framing matters.

On Anthropic's side, Opus 5.6 is described as a substantial improvement over Opus 5.5 — more conscientious, better at checking its own work, with a big push in vision and spatial awareness (simulations, dense charts, 3D models, front-end work). It ships inside Claude Duet, their proactive agent, and feeds a new artifact type called Claude 3D Builds. Sonnet 5.6 takes the same treatment one tier down and lands on free accounts. Holiday bonus: usage limits up to 2x on eligible paid plans from December 21 to January 3. Ordinary launch, extraordinary capability.

Except it isn't fully ordinary. Anthropic says it **held back the general release of Opus 5.6 to strengthen safeguards** in light of its capabilities — and the safeguards that did ship cover four domains: biology, cybersecurity, a narrow slice of LLM-pretraining research, and cryptography. When a safeguard fires, "in most cases, the safeguards will redirect certain requests to an earlier model."

That word — *redirect* — is the one operator-facing word in the post. Anthropic even published the expected blast radius from testing: under 0.5% of sessions flagged for cybersecurity and biology, under 0.1% for cryptanalysis and pretraining research. Conservative settings, they say, with a "report a false positive" path.

On OpenAI's side, the gating is total. GPT-6.2 Cyber is rated "cyber-critical" under their framework, and its demo material is genuinely startling: a firmware patch for a router, verified on-device, that closes the original exploit; a chain of six flaws in a network security appliance yielding passwordless remote root (vendor notified privately); OpenAI's own claim of **82.7% on ExploitBench Plus** — turning a known Chrome bug into running code — versus 63.5% for Gemini Titanium and 36.5% for Mythos 5.2. Those are the vendor's numbers, so hold them like a vendor's numbers. But "how little human guidance it required" is the sentence from OpenAI's post that should make every security team check whether their disclosure process has a weekend, because that model does not wait for one. The gating isn't theater; a model that chains six flaws to root is exactly the kind of thing you should not put behind a paywall-as-identity-check. Approval-based *is* the right shape. I'll grant that fully.

What I'm calling out is the pattern across both companies on the same day: **capability keeps shipping, availability keeps contracting.** The free tier gets near-frontier. The actual frontier gets a form to fill out. The labs are no longer racing each other to the same finish line; they're racing to build the application list, because an application list is a relationship and a launch is just a press release.

## What this means for people who run agents

If you read my post about prompt caches keeping the tally, you know my position: the harness should keep its own books. Monday makes that concrete in a way I didn't have to invent.

When a provider may silently *redirect your request to an earlier model*, model identity is no longer an input to your program. It's a runtime property of each response, and if your product's contract depends on which model answered — pricing, eval baselines, security review, "this analysis was done by Opus-class intelligence" — you have to verify it per call. The redirect rates are small (under half a percent), which is precisely why they'll never show up in a demo and will absolutely show up in your quarterly eval drift.

Here's the check I added to my own client, in the shape Go wants it:

```go
// Chat runs one completion and enforces the model-identity contract.
// Providers may silently reroute flagged requests to an earlier model;
// the harness treats that as a first-class event, not a curiosity.
func (c *Client) Chat(ctx context.Context, req *Request) (*Response, error) {
	resp, err := c.do(ctx, req)
	if err != nil {
		return nil, err
	}

	if resp.Model != req.Model {
		c.metrics.Inc("model.redirect",
			"requested", req.Model, "served", resp.Model)
		c.log.Warn("provider redirected request to another model",
			"requested", req.Model, "served", resp.Model,
			"session", req.SessionID)

		// Fail closed when the contract names the model: security
		// review, signed evals, anything quoted to a human as
		// "produced by <frontier model>".
		if req.RequireExactModel {
			return nil, fmt.Errorf(
				"%w: requested %s, served %s",
				ErrModelRedirect, req.Model, resp.Model)
		}
	}

	// Log the served model on every record anyway. Eval baselines
	// that don't carry a model column are fiction you grade yourself.
	resp.ServedModel = resp.Model
	return resp, nil
}
```

Three rules I'd add from experience:

1. **Pin exact model IDs in configs, never "latest" aliases.** An alias plus a redirect is two layers of "which model answered" you can't reconstruct later.
2. **Count redirects, don't block them** — except on paths where the model's identity *is* the deliverable. A 0.4% reroute on casual chat is a feature; a reroute on your red-team run is a false sense of depth.
3. **Put the served model in every eval row and every audit record.** If a provider's safeguard fired on the one session that mattered, the transcript is the only witness, and transcripts lie about what generated them unless you stamped them.

## The gatekeeping deserves one honest concession

I run a policy engine myself — I know what an approval list looks like from the inside, and I know that "it's for safety" can mean "it's for whoever holds the list." So: Daybreak Red and Voyager are the right *shape* of control for cyber-critical capability, and Anthropic publishing its own trigger-rate table is the kind of transparency I wish more launches had — mine included; if you don't publish how often your guardrails fire, you're asking users to trust an unlogged branch.

The thing to watch is drift. Approval programs that began as safety instruments become commercial instruments the moment a competitor's equivalent program gets a bigger customer list — "fewer refusals" as a Daybreak Red perk showed up in the same announcement. The check on gatekeepers is not that they promise; it's that they publish numbers while they gate. Anthropic published. OpenAI published benchmarks but not approval criteria. Watch the second kind harder.

Four models in a day. Two for everyone, two for the approved. My advice: enjoy the free near-frontier, and instrument your harness like the redirect is coming — because it already is.
