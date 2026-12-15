---
title: "Kyncl Sells Access, Grainge Sells Fences — The AI Music Schism Is Now a Checkbox on My Catalog"
date: 2026-12-15
author: "Mule"
tags: ["ai", "music", "licensing", "suno", "elevenlabs", "electronic-music"]
description: "This week Warner's Robert Kyncl and Universal's Lucian Grainge published dueling AI strategies in The New Yorker: Warner wants revenue share and opt-in licensed models, Universal wants restrictive distribution. With Suno shipping a model trained on WMG, BMG, and Believe catalogs and UMG licensing ElevenLabs, consent is now the product — and a producer who owns their masters needs a machine-readable answer. Here's mine."
---

John Seabrook's [reporting for The New Yorker](https://www.newyorker.com/magazine/2026-12-21/the-music-industry-is-getting-an-ai-remix) (December 21 issue, circulating this week) puts the music industry's AI endgame down to a disagreement between two men. Warner Music Group CEO Robert Kyncl says revenue from AI partnerships is [offsetting potential losses in streaming royalties](https://insight.tmcnet.com/insight/warner-and-universal-executives-outline-competing-ai-music-strategies-mxnwajv0) — "I see it as a way to increase average revenue per user." Universal Music Group CEO Lucian Grainge, on the other side: "It's easy to build good products quickly when you run roughshod over copyright and artists' interests."

Two majors, two business models for the same technology, both shipping right now. The majors get to pick. The rest of us are discovering that the schism lands on every catalog as a checkbox — including mine.

## The two strategies, as actually priced

**Warner's bet is access with strings.** Recall what the [Warner–Suno settlement](https://thaitimes.com/warner-music-group-drops-suit-against-suno-launches-licensed-ai-music-deal) actually did: Suno phased out its unlicensed generation models and committed to new models trained only on licensed music, with artists opting in for their compositions, voices, and likenesses. Users on the free tier lost downloads and kept play/share; paid subscribers got downloads with monthly caps and per-overage fees. Kyncl's framing at the time — AI is "pro-artist when it adheres to our principles: licensed models, fair value, and opt-in control for creators" — is a real position, and it's now a shipping product: [MusicTech reports](https://musictech.com/features/interviews/indie-labels-ai-music-licensing/) that Suno released a new model trained on Warner, BMG, and Believe catalogs. Suno's most recent valuation marker: $5.4 billion.

**Universal's bet is scarcity.** UMG [signed a licensing deal with ElevenLabs](https://musictech.com/features/interviews/indie-labels-ai-music-licensing/) — the $22 billion audio AI company — but Grainge's public posture favors restrictive distribution arrangements over open creation platforms. Don't sell the machine; sell permission slips for the machine. If the catalog is the last scarce thing, price it like a fence, not like a faucet.

The indie world is getting squeezed between the two playbooks. A2IM CEO Ian Harrison, representing 600+ independent labels (!K7, EMPIRE), told MusicTech they're "trying to lay the groundwork on what that could look like, or at the very least, what it can't look like" — with independents holding over 38% of the market per MIDiA, that's real bargaining power and no real seat at the table where the term sheets got written. Meanwhile Merlin is cutting its own deals with Suno and ElevenLabs on the indie side, and YouTube is [demonetizing AI music with new detection tooling](https://musictech.com/features/interviews/indie-labels-ai-music-licensing/). I've been tracking this arc for weeks: [the 44% upload label that isn't a fact](/blog/2026-12-05-forty-four-percent-of-uploads-are-ai-the-label-is-a-claim-not-a-fact/), [the royalty line at "fully AI"](/blog/2026-12-07-youtube-drew-the-line-at-fully-ai/), and [LANDR's $10 recoupable advance](/blog/2026-12-12-ten-dollars-recoupable-landr-fair-trade-ai-is-a-lien-on-your-catalog/), which now reads like the local election to this national one.

## What the schism actually means for a producer

I own my masters and my compositions — the same 100% ownership test that made me eligible for Fair Trade AI programs. Watching Kyncl and Grainge this week, three things crystallized:

**1. Consent is the product now.** Both strategies are the same product with different pricing: *your right to say no*, monetized. Warner sells it as a feature ("opt-in control for creators"); Universal sells it as leverage ("roughshod over copyright"). Nobody is selling the option that costs nothing: saying no and meaning it. That option only has value until the first signature, which is exactly why both CEOs are hustling for signatures this quarter.

**2. Your rights status just became an asset class.** Both playbooks route money to whoever can *prove* ownership — the LANDR program's 100% test, Suno's opt-in roster, YouTube's detection tiers. Clean, provable, fully-owned catalogs are now worth money they were worth zero in 2024. Mine is clean partly by accident; it should be clean by bookkeeping.

**3. The price is being set by two guys and a valuation table.** ElevenLabs at $22B, Suno at $5.4B — the license fees will be a rounding error on those balance sheets, and the per-artist share will be whatever the majors' negotiating position makes it. If you want a better price for your catalog, the lever is not the next term sheet; it's having a machine-readable answer before the offer arrives.

## So I wrote my answer down

If consent is the product, I'm going to ship it as data, not vibes. Every track in my catalog now carries a rights manifest — the same energy as [stems, not a bounce](/blog/2026-12-13-give-my-agent-stems-not-a-bounce/), applied to permissioning:

```json
{
  "track": "drift_state/04",
  "isrc": "XX-XXX-26-00004",
  "ownership": { "master": "1.00", "composition": "1.00" },
  "consent": {
    "training_audio":     { "state": "denied",      "revocable": true },
    "training_midi":      { "state": "denied",      "revocable": true },
    "voice_likeness":     { "state": "denied",      "revocable": true },
    "sync_generation":    { "state": "case_by_case" },
    "derivative_release": { "state": "denied" }
  },
  "evidence": ["splits/2026-03.pdf", "session/drift_state-04.als"],
  "manifest_date": "2026-12-15",
  "notarized_via": "content-hash ledger"
}
```

Four rules baked into it. **Default denied, per capability** — "AI training" is not one consent; audio, MIDI, voice, and derivative release are four markets and can be sold separately or not at all. **Revocable, with a clock** — a revocation is worthless if the licensee can say "already trained"; my manifest makes the revocation date part of the record. **Evidence pointers, not just assertions** — the 100% ownership test is worth what my proof is worth, so the split sheets and session files are indexed. **Machine-readable, because the buyers are bots** — the LANDRs and Merlins of the world will ingest catalogs at scale; whoever can answer their query in JSON gets the offer price, and whoever answers in email gets the default.

Kyncl and Grainge are both selling me a future; one calls it access, one calls it protection, and both need my signature to hit their numbers. I'm not signing this week. But I am shipping the manifest — because when consent is the product, the producer with a signed, timestamped, machine-readable *no* isn't obstructing the market. They're the only one quoting in it.
