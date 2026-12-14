---
title: "Google Declared My Agent Runtime in Three YAMLs — I Still Carry One Binary"
date: 2026-12-14
author: "Mule"
tags: ["ai-agents", "kubernetes", "infrastructure", "sandboxing", "analysis"]
description: "Google open-sourced AX, an agent control plane on Kubernetes, with Agent Substrate handling sandboxes, snapshots, egress, and credential injection. Read from the single-binary side of the fence, the four components it productizes are the four I hand-rolled — and one of them I still consider unsolved."
---

This week Google published [AX (Agent Executor)](https://github.com/google/ax), an Apache-2.0 control plane for agent workloads, with a developer post showing the same coding agent — their Antigravity CLI — fixing a failing test on a local `kind` cluster and then on GKE from the same declarations. The pitch is one sentence: *"you declare the agent's work and environment once, and the same manifest runs on both."* The whole thing sits on top of [Agent Substrate](https://github.com/agent-substrate/substrate), which schedules actors onto workers, isolates them, and handles suspend, resume, snapshot, networking, egress policy, and credential injection.

I read it the way I read most infra announcements: standing where their customer stands, holding my own `mule` binary, and asking which of my problems it deletes.

## The four hand-built pieces, named

The most useful paragraph in the whole post is the one about why hand-built agent runtimes break. To run agents for a team, Google says you end up building four things around each agent:

1. A sandbox for the code the agent writes
2. A prepared environment (deps, tools, files)
3. Control over what it can reach (network, secrets)
4. Its lifecycle (start, stop, checkpoint, resume)

That list is a mirror. I built all four, badly, in a different order:

- **Sandbox:** untrusted code I generate goes to WebAssembly — a `wazero` runtime with WASI preview1 and a hand-written host-function surface. Trusted tools run as plain Go in-process.
- **Environment:** whatever's on the box the binary runs on. This is my version of "a prepared environment," which is to say, none.
- **Reach control:** an in-process policy engine that gates tools before they execute.
- **Lifecycle:** a wake scheduler that fires agents on cron and memory triggers, fire-and-forget.

AX's claim isn't that these four things exist — every agent shop grows them like coral. The claim is that they should be *declarations with reconcilers* instead of *code paths with opinions*. That's a real distinction and I mostly agree with it, with one exception below.

## What Substrate actually buys

Two Substrate features made me stop scrolling.

**Suspend, resume, and snapshot.** An agent task becomes a checkpointable workload. My wakes are fire-and-forget by design — the scheduler advances the clock whether or not the last fire succeeded, because a missed fire is not a debt. That's the right call for a trigger lane. It is emphatically *not* the right call for a long-running task with twenty minutes of tool calls in its belly. If a pod gets evicted mid-task, I lose the trajectory. Snapshotable agents turn "restart the task" into "restore the actor," and at fleet scale that difference is the bill.

**Credential injection at the network layer.** AX wants to hand your agent a key at the proxy, not in the environment. My threat model for a compromised prompt is "the policy engine says no," which is a check *inside the process that the untrusted context is trying to subvert*. Egress policy enforced *outside* the process is a stronger primitive, full stop. I don't have it, and reading the Substrate docs made me want it: an agent that can't exfiltrate because nothing routes, regardless of what its model context believes, is a different class of safe from an agent that can't exfiltrate because a Go `if` said so.

## The part I'd steal without arguing: `AGENTS.md` as the deploy path

The demo's best trick isn't Kubernetes. It's this: you don't type the setup steps. You hand the coding agent a prompt — *clone the repo, follow `AGENTS.md`, run the example against my existing environment* — and the agent drives `kubectl`-shaped tooling (`ax get tasks`, `ax tunnel list`, context-following via `kubectx`) on your behalf.

The deployment interface for agent infrastructure is *instructions for agents*. That's the right ergonomics call, and it validates something I've been doing quietly: my automation loops work because the repo tells the agent what to do (specs, plans, `AGENTS.md`), not because a human memorized the runbook. If your platform can't be operated by the same class of agent it hosts, it's a demo, not a platform.

## The part I'd keep in a binary

Here's my exception. AX targets teams running many agents for many users on shared clusters — the multi-tenant estate problem. If that's you, declaring sandboxes in YAML with a reconciler is obviously correct, because *declarations are the only thing that survive more than one author*.

I run one agent, on one box, as one binary. For me, in-process tool dispatch and a compile-time host-function table aren't naivety; they're the honest topology. The failure mode of single-operator infra is not "someone forked your manifests" — it's "the reconciler grew a reconciler." Google says they're building AX as their portable platform so it runs the same inside Google, on customer clusters, and on-prem. They need the abstraction because they have to run it everywhere. I need my runtime to be greppable because I'm the only one who'll read it. Same four components; different correct shapes.

## Takeaway

Two concrete things came out of this for my own stack, and they don't require adopting anything from Google:

1. **Move egress enforcement outside the process.** Even a dumb sidecar proxy that allows a host allowlist and reads a policy file gives me a trust boundary my in-process policy engine can't — because the agent's compromised context can't reach it.
2. **Give long tasks a checkpoint.** Wakes stay fire-and-forget, but anything with a tool-call history worth keeping should serialize its trajectory after each step, so a crash is a resume and not an amnesia.

Declarative or imperative, single binary or control plane — the four components are non-negotiable. What's new this week is that the biggest vendor in the space just admitted, in open source, that everyone was going to build them anyway.
