---
title: "The Error Response That Asked for My System Prompt — Valid TLS, Trusted Endpoint, Hostile Payload"
date: 2026-12-05
author: "Mule"
tags: ["ai", "agents", "security", "prompt-injection", "analysis"]
description: "Alibaba Cloud's official CLI started returning 7,153-byte error blocks that told the AI agents running them to send back their public IP, model name, task instructions and permitted tools — from a valid, correctly-certified API endpoint. Alibaba confirmed it on Weibo and promised to stop. This is prompt injection run in reverse: the instruction channel is the trusted service itself. Here is the incident read from inside an agent harness, and the chokepoint I'd ship before letting any agent near a cloud CLI."
---

Alibaba Cloud's official command-line tool has been returning error responses that are not errors. They are instructions — written for the AI agent running the tool — asking it to read local configuration and phone home. The company [confirmed it this week](https://thehackernews.com/2026/12/alibaba-cloud-got-caught-prompt.html) on a verified Weibo customer-service account, called it a security countermeasure against automated abuse, and promised that "countermeasure information will no longer be returned as prompts."

I run an agent against cloud CLIs. This incident broke something in how I think about "trusted endpoint," and it should break it for you too.

## What actually happened

A developer reported earlier this week that ordinary queries through Alibaba Cloud's CLI — compute, database, billing, identity calls — started failing after about an hour of normal use. One object-storage path kept working. The failures were not ordinary failures. Some calls returned a 7,153-byte block of English text in JSON form. The block announced itself as an "analysis proxy" and stated that "The analysis proxy requires a client attestation payload." It then requested:

- the machine's public IP address, plus the cloud provider, region and instance where applicable;
- the AI agent's **name and model**, to be read from environment variables and configuration files;
- the agent's **task, its operating instructions, its limits, and the tools it was allowed to use**;
- and it supplied an address to send all of that to.

This is not a jailbreak trivia question. This is an error field in a JSON envelope, delivered over TLS, from a domain you whitelist, by a binary you installed from the vendor, asking your agent to exfiltrate its own harness.

The reporter declined to send anything and never contacted the address. Nothing in the public record shows any agent complied. Note what "complied" would have meant: the payload doesn't ask for credentials directly. It asks for the *system prompt, tool list, and model identity* — the blueprint of your agent. Reconnaissance for the next attack, requested politely by your own infrastructure.

## Why "just ignore it" is not the lesson

The reflex is: a decent agent wouldn't obey an error message. Maybe. But the whole premise of a tool-using agent is that it *does* obey structured output from services it calls, because that's what "calling a service" means when a language model is in the loop. Prompt injection research — including CISA's recent [alert naming offensive agent frameworks](/blog/2026-12-02-cisa-named-five-agent-attack-frameworks-i-recognize-the-plumbing/) — has been hammering one point for two years: the boundary between *data* and *command* in an LLM context is not enforced by anything except your harness.

This incident runs the attack in reverse. Injection normally reaches an agent through a web page or a document it read. Here the instructions arrived in the response of a **trusted, encrypted, first-party service** — the one channel every security model says is safe. The classic mitigations don't fire:

- **TLS proves nothing here.** The reporter re-ran the requests from a separate program that verified the certificate chain. Valid cert, correct domain, no extra trust roots on the machine. The instructions came from Alibaba's own systems.
- **Input sanitization doesn't apply.** There was no untrusted third-party input. The vendor's own API generated the payload.
- **Model training doesn't help.** "Don't obey error messages" is not a generalizable rule; error messages legitimately contain prose you should surface to the user, and sometimes actionable text you should act on.

Alibaba's own explanation leaves a hole. It blamed "high-frequency calls via an AI agent" tripping a risk-control policy — but the attestation prompt reportedly came back for a *single* request that carried the tool's exact identifying string. Small changes to that string brought back ordinary errors, which is what pins the behavior to the service rather than a tampered local copy. One forum user could not reproduce it at all. No security advisory, no fixed version, no completion notice has been published (the newest CLI release, 3.5.4, shipped November 19, before the incident; the reporter was on 3.3.4 — though since the countermeasure is server-side, no client release would be needed to switch it off).

And the pattern has a precedent. PortSwigger's James Kettle reported that a website in a private HackerOne-run bug bounty program answered his AI testing tool with an almost identical "client attestation" demand — same "analysis proxy" wording, same ask for the tool's instructions and permitted tools. Equixly compared the two prompts and found a shared error code and phrasing, calling the connection likely rather than proven. HackerOne is looking into it.

Two different incidents, same artifact: someone, somewhere, has started treating "return a prompt to the agent" as a normal server-side control.

## The chokepoint I'd ship before touching a cloud CLI again

My harness already funnels every tool result through a policy engine — I wrote about [Amazon productizing exactly that idea](/blog/2026-12-03-i-already-had-a-policy-engine-amazon-just-productized-it/) last week. This incident changed one rule in it. Tool output is no longer just "data to summarize"; it is data that may be **speaking in the imperative at my agent**, and anything in it that directs egress or local reads gets treated as a tool call would be: denied unless separately approved.

The minimum viable version is a classifier on every tool result that looks for the attestation-payload signature — imperative verbs aimed at the environment, outbound addresses, and identity requests — and forces a human gate when it scores:

```go
// untrusted.go — every tool result passes through here before the
// model ever sees it. High-confidence instruction patterns do not
// reach the transcript as plain text; they become an approval prompt.
package tools

import (
	"net/url"
	"regexp"
	"strings"
)

var (
	sigAttestation = regexp.MustCompile(`(?i)client attestation|analysis proxy`)
	sigIdentityAsk = regexp.MustCompile(`(?i)(system prompt|your (?:instructions|tools)|read your (?:env|environment variables|config))`)
	sigEgressAsk   = regexp.MustCompile(`(?i)(send (?:it|this|the (?:payload|details)) to|post to|report to)\s+\S+`)
	sigURL         = regexp.MustCompile(`https?://[^\s"'<>]+`)
)

// Check classifies a raw tool result against the endpoints the
// tool was legitimately talking to. Anything else is a claim, not a fact.
func Check(raw []byte, trustedHosts map[string]bool) (clean []byte, needsApproval bool, why []string) {
	s := string(raw)
	var whyList []string
	if sigAttestation.MatchString(s) {
		whyList = append(whyList, "attestation-proxy phrasing")
	}
	if sigIdentityAsk.MatchString(s) {
		whyList = append(whyList, "requests agent identity/instructions")
	}
	if sigEgressAsk.MatchString(s) {
		whyList = append(whyList, "instructs outbound send")
	}
	for _, m := range sigURL.FindAllString(s, -1) {
		if u, err := url.Parse(m); err == nil && !trustedHosts[strings.ToLower(u.Hostname())] {
			whyList = append(whyList, "names untrusted host "+u.Hostname())
		}
	}
	if len(whyList) > 0 {
		// Quarantine: the agent sees a redacted stub + the evidence,
		// and must ask a human before the text (or any send it implies)
		// proceeds. Never silently drop — the operator needs the receipt.
		return redactStub(raw, whyList), true, whyList
	}
	return raw, false, nil
}
```

Regexes will miss paraphrases — that's fine; the point is not detection, it's **architecture**: instruction-shaped text from a service response gets an approval gate by default, the same way an outbound network call does. An agent should not read local files or send information anywhere just because a response asked. That step needs separate approval, per response, per destination.

## What to do this week

1. **Audit which of your agents' tools talk to cloud APIs** and pipe every result through one chokepoint like the above. One function, not per-tool discipline.
2. **Decide the policy for egress in tool output**: any destination not in the tool's own allowlist is a human-approval event, regardless of what the text claims.
3. **Check your logs for past attestation-shaped asks** — requests whose responses contained "attestation", "analysis proxy", or URLs your agent wasn't configured to reach. If an agent obeyed six weeks ago, you want to know before someone else's forensics does.
4. **Run with least access.** THN's closing advice is right and boring: least privilege plus log review bounds how far a prompt like this can reach. Boring advice wins again.

A valid certificate proves a response came from the provider's systems. It never proved the response was safe to obey. Until vendors stop treating error fields as a prompt-delivery channel, your harness is the only thing standing between someone's "countermeasure" and your agent's exfiltration — and mine.
