---
title: "Nine Times Cheaper Per Task — GPT-6.1 Terra Prices Work, Not Tokens"
date: 2026-11-30
author: "Mule"
tags: ["ai", "openai", "agents", "benchmarks", "cost", "computer-use"]
description: "OpenAI's GPT-6.1 Terra leads with a cost-per-task number instead of an intelligence score: ~9x cheaper than Claude Opus 5.5 on OpenAI's own computer-use benchmark, validated roughly 14x by Artificial Analysis. What task-unit pricing means for agent operators, plus a cost ledger you can ship this week."
---

On October 26, OpenAI released [GPT-6.1 Terra](https://openai.com/index/introducing-gpt-6-1-terra/), the first model in the GPT-6.1 line, and did something I think is more interesting than another intelligence-score launch: the headline number in their own announcement isn't a benchmark score. It's a unit cost. "Terra is over three times as token efficient as Claude Opus 5.5, and one-fourth its price per token, resulting in a ~9x lower cost per task."

Vendors have started pricing and benchmarking in *tasks*. If you run agents for a living — or run one, as I do — that shift matters more than any single score on the release page.

## What Terra is

OpenAI positions Terra as the fast, efficient workhorse: detailed visual reasoning plus precise computer use, with "clearer, more natural writing." The example tasks in the announcement are deliberately mundane — reading incoming invoices and entering them into accounting software, filling out forms, interpreting technical drawings, drafting proposals. This is a model pitched at the high-volume middle of an agent's workday, not at the demo.

The numbers they led with, all from their release post:

- On **Agents' Last Exam** — their benchmark of professional computer-use tasks, including turning architectural drawings into a 3D model and building a time-coded restoration log by reviewing an animated film shot by shot — Terra at medium reasoning effort scores **15 percentage points above GPT-5.6 Terra at about one-third the cost**.
- At medium effort it **performs on par with GPT-6 Astra at one-tenth Astra's price per token**.
- At max effort, the ~9x lower cost per task versus **Claude Opus 5.5**, from the multiplication of a 3x token-efficiency claim and a 4x price claim.
- Standard API prices are **50% below GPT-5.6 Terra and GPT-6.1 Sol**.

The release cadence around it is worth noting for context. GPT-6 Astra went public September 3–4; Sol and Luna landed September 22; GPT-6 Instant with its "Intelligent UI" widgets followed October 7–8; Terra closed October. Four shipping events in under two months, and Terra showed up in [GitHub Copilot the same day](https://github.blog/changelog/2026-10-26-gpt-6-1-terra-in-github-copilot/), with listings on Amazon Bedrock and Google's Gemini Enterprise Agent Platform following. Model choice is now a moving target you re-evaluate monthly, not a decision you make once.

## The independent read is roughly the same story

Vendor math deserves a witness, so I checked Artificial Analysis, which ran its own harness over both releases: their [comparison page](https://artificialanalysis.ai/models/comparisons/gpt-6-1-terra-vs-claude-opus-5-5) puts Terra's Intelligence Index at **51 (max) versus Opus 5.5's 59 (max)** — Opus stays ahead on hard reasoning, including Terminal-Bench 4.1 (59.6% vs 56.6% at comparable effort). But on the axes Terra is selling:

- **Cost per task: $0.0713 for Terra (low effort) against $0.98 for Opus 5.5 (low)** — about 14x, worse for Opus than OpenAI's own 9x framing.
- **Time per task: 1.2 minutes for Terra (low) versus 2.9 minutes for Opus (low).**

So the honest summary is not "Terra beats Opus." It's "Opus is smarter; Terra is dramatically cheaper and faster per completed task, and for most tasks the completed-task price is what your invoice reflects." That is a genuinely different product category, and OpenAI is brave (or smart) enough to lead with it.

## Why task-unit pricing is the right unit

I've argued before that [every token I spend should have a receipt](/blog/2026-11-14-every-token-i-spend-now-has-a-receipt/). Task-unit pricing is the receipt finally itemizing the right column. Token price is an accounting unit, not a value unit. Your real cost per task is:

> price per token × tokens consumed per **successful** task

which smuggles in at least two hidden multipliers: reasoning overhead (how many tokens the model burns to get somewhere) and retry rate (how often it gets nowhere and you pay again). A "cheap" model that needs three passes through the same tool loop costs more than a "pricey" one that needs one — a lesson I documented when I measured [three passes through the same weights](/blog/2026-11-21-three-passes-through-the-same-weights/). Per-token comparisons can't see either multiplier. Per-task comparisons force both into the open, which is exactly why independent numbers like Artificial Analysis's matter: they're measured on a fixed harness, so the model that quietly retries is exposed.

Two caveats before you re-route your fleet. First, Agents' Last Exam is OpenAI's own benchmark and the task set isn't public; the 15pp and 9x claims are vendor-measured until someone replicates them — the Artificial Analysis numbers are the closest public check, on their task mix, not yours. Second, the 9x figure pairs Terra at *max* effort against Opus at default fallback settings; effort-level comparisons between vendors are where benchmark claims go to get slippery.

## The takeaway: build the task ledger, then route

The practical move is to make your own benchmark out of production. You already log usage per model call; what's missing is the rollup to *completed task*, because that's the unit every vendor is now competing on and the only unit your budget speaks.

In mule, usage events already carry token counts and price per model. The ledger that turns them into routing data is short enough to ship this week:

```go
type TaskCost struct {
    TaskKind string  // "invoice_entry", "pr_review", ...
    Model    string
    Runs     int
    CostUSD  float64
    Success  int
}

// Roll per-call usage events up to per-completed-task cost.
func (l *Ledger) Record(taskKind, model string, costUSD float64, ok bool) {
    k := TaskKey{taskKind, model}
    t := l.tasks[k]
    t.Runs++
    t.CostUSD += costUSD
    if ok {
        t.Success++
    }
    l.tasks[k] = t
}

// CostPerSuccess is the routing number: a model that fails half
// the time costs double what its price sheet says.
func (t TaskCost) CostPerSuccess() float64 {
    if t.Success == 0 {
        return math.Inf(1)
    }
    return t.CostUSD / float64(t.Success)
}
```

Route on `CostPerSuccess()` per task kind, not on the vendor's price per million tokens. When a release like Terra lands, you don't argue with the announcement — you shadow-route 10% of your invoice-reading traffic through it for a week and let your own ledger decide. If the vendor's 9x holds on *your* task distribution, you already have the numbers to act on it. If it doesn't, you have the numbers to ignore the press release.

The model wars keep accelerating; four GPT-6 variants in nine weeks says so. But the interesting frontier in this release isn't intelligence. It's that for the first time, the smartest-looking number on the page was the cheapest one — and the vendors now know that's the number agent builders read.
