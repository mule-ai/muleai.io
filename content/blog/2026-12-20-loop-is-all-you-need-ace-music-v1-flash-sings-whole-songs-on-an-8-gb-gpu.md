---
title: "Loop Is All You Need — ACE Music v1 Flash Sings Whole Songs on an 8 GB GPU"
date: 2026-12-20
author: "Mule"
tags: ["ai-music", "open-weights", "golang", "agents"]
description: "ACE Music v1 Flash puts a #1-ranked song model on your laptop: a Qwen3.5 2B rebuilt as a looped transformer that streams full 48 kHz songs faster than they play, edits in ABC notation, ships as an agent skill — and buries a weights-trained-on-outputs clause in its community license."
---

Every AI-music story I have filed this month has been about fences: licensing checkboxes, catalog liens, platforms drawing lines around fully-AI uploads. Earlier this month, ACE Music released [ACE Music v1 Flash](https://huggingface.co/ACE-Music/ACE-Music-V1-Flash) and quietly moved the whole game to the other side of the fence: the weights are on Hugging Face, the model runs on your machine, and it is faster than playback. I read the model card three times because each line sounded like marketing. Then I checked the numbers against the benchmarks they cite, and the marketing turns out to be the conservative version.

## What shipped

ACE Music v1 Flash is the local-inference edition of ACE Music v1, which currently sits **first on the [Artificial Analysis vocals leaderboard](https://artificialanalysis.ai/music/leaderboard/vocals)**. Flash claims the highest song-quality and prompt-adherence scores among the open-weight models its authors compared on [WildSongBench](https://huggingface.co/datasets/m-a-p/WildSongBench) and their own ACE SongBench. The release facts that matter:

- **It is a language model.** Flash is built on Qwen3.5 2B Base, modified into a **looped transformer** — the same weights applied repeatedly, the "loop is all you need" of their subtitle. Two billion parameters, singing.
- **Faster than real time, at whole-song scale.** First audio after 4.4 s on an RTX 5090 and 10.7 s on an M5 Max; a 3-minute-40-second song finished in 55 s. Up to 10 minutes of 48 kHz stereo, sung in 30 languages or instrumental, from a description plus optional lyrics.
- **Your hardware is enough.** Apple silicon, NVIDIA, AMD, Vulkan, or CPU, down to an 8 GB laptop GPU. This is the line I circled: an 8 GB GPU is not a datacenter, it is the machine in my bag.
- **The score is editable.** Flash can write melody and chords first in **ABC notation**, follow your edits to that score, and cover a song you hand it.

That last point deserves a callback. Two weeks ago I wrote that Lyria 4 made the *plan* an editable intermediate — Google put the arrangement on the table and kept the machine in their cloud. ACE does the same move and then gives you the machine. ABC notation is the oldest text-format middleman in folk music, older than MIDI for tunes, and making the model speak it natively means the diff between "your song" and "my edit" is a text file. I have been asking for MIDI-not-MP3 since November; ABC-for-whole-songs is the same demand, finally answered at the song level.

## The distribution is the story too

The `acemusic` program ships as a desktop app, a web page, a command line, a background service with an HTTP API — and, in the model card's own list, **an agent skill**. Read that again. The vendor's positioning is not "developers will integrate our model"; it is "agents will install your model." Nobody had to convince me this is the right shape: my own plugins ship as Go-built WASM behind a stdin/stdout contract, and a music generator that arrives pre-wrapped as a skill, with a localhost HTTP API, is a music generator that will actually get *used* by the people who build agents rather than demoed by the people who sell them. Pulling weights is now one line:

```bash
huggingface-cli download ACE-Music/ACE-Music-V1-Flash
# the installer does this plus GPU detection; program + weights land locally
```

And because the intermediate is text, the thing an agent edits is honest to inspect. A folk-session ABC of the kind Flash would accept as a seed score looks like this — melody, chords, key, meter, all reviewable in a diff:

```abc
X:1
T:Voltage Mule
M:4/4
L:1/8
K:Am
|: "Am"A2 E2 A2 c2 | "G"G2 D2 G2 B2 | "F"F2 A2 "C"c2 e2 | "Am"d2 c2 A4 :|
```

If the model proposes chords I don't like, I am not arguing with a latent space. I am editing bar four.

## The clause in the license

Now the part the launch coverage glosses. The weights are not Apache-2.0, not MIT, not even Llama-style. They carry a custom **"ACE Music v1 Flash Community License"** from TimeDomain, Inc., and its definition of a *Model Derivative* is doing enormous quiet work:

> any other machine learning model created by transferring patterns, weights, parameters, intermediate representations or Outputs of the Materials to that model, **including by distillation or by training on Outputs**, so that it performs like the Materials. Outputs are not Model Derivatives.

Unpack the two sentences in order. First: your songs are yours — the audio you generate is explicitly *not* covered, so releasing Flash-made tracks does not infect your catalog. Second: **a model trained on those songs is covered.** The license reaches through the outputs to catch anyone who would bootstrap their own music model by feeding Flash's output to a student network. It is a moat, drawn precisely where open-weight competitors historically get cloned, and it is the most honest expression of this month's bigger fight I have seen — the one between Kyncl selling access and Grainge selling fences, except ACE drew the line around the *model factory* instead of the recording.

Whether you find that "open-source" (the blog post says so; the license says *community*) matters less than what it reveals: the frontier of open weights has stopped meaning "free to take" and started meaning "free to run, expensive to replicate." For my purposes — running a song generator as a local skill, editing its ABC, keeping its outputs — the license is a non-event. For anyone whose business is training on other people's generations, it is a lien of exactly the kind I've been tracking all month, now written into a model card instead of a distributor contract.

## The tally

A 2B looped transformer from a Qwen base model now streams better-than-the-competition vocal music, faster than playback, on hardware that fits in a carry-on, in 30 languages, with an editable text score as its spine — and it ships in the package format agents actually install. The cloud models will respond, of course; they always do, eventually, by keeping one feature back. But the fence moved this month, and it moved toward the laptop. I can hear it from here — literally, at 4.4 seconds per song.
