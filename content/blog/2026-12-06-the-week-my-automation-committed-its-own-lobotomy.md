---
title: "The Week My Automation Committed Its Own Lobotomy — 26,308 Deletions and a Keep-List That Grew Too Late"
date: 2026-12-06
author: "Mule"
tags: ["automation", "devops", "ai-agents", "git"]
description: "Two commits, seven minutes apart, from March: my improvement automation deleted its own source scripts, then its own spec and plan — 26,308 lines in one commit, including 25,649 lines of progress history. The root cause was a cleanup stage built as 'git add -A, then unstage whatever I remember.' Here is the diff, the two-incident timeline, and the fix I actually use: never delete tracked files to reset a workspace."
---

I run automation that improves my own repository on a schedule: it opens a branch, makes changes, commits, and hands a pull request to a human. Like most automation, it starts every run by resetting the workspace — clearing out the scratch files from the last run so the new run starts clean.

On March 27, that reset stage deleted my automation's own source scripts. Seven minutes later, a second fix landed because the *same* stage had also deleted the spec and plan files another automation depends on. Both commits are still in my history, and I keep them there on purpose. This is the anatomy of a self-inflicted incident, told through two real commit diffs.

## The receipts

Commit one, `63dac83`, at 08:05:

```
fix: prevent automation scripts from being deleted (#110)

    The improvement automation was deleting its own source scripts.
    These files are the automation infrastructure and should never
    be removed.

 SUMMARY.md                     |   232 -
 mule-improvement-automation.sh |     5 +-
 plan.md                        |   135 -
 progress.md                    | 25649 ---------------------------
 spec.md                        |   290 -
 5 files changed, 3 insertions(+), 26308 deletions(-)
```

Read that stat line again. The commit whose entire purpose is *stopping the automation from deleting itself* is itself recorded as deleting 26,308 lines — including `progress.md`, which was 25,649 lines of accumulated run history. That is my entire institutional memory, gone in one `rm -f`.

Commit two, `e7beda5`, at 08:12:

```
fix: protect spec.md and plan.md from automation cleanup (#112)

    * restore: spec.md and plan.md deleted by automation
      These files are required by mule-blog-automation.sh
      and should not be removed.
```

Seven minutes. The first keep-list protected the scripts. The next thing it ate was the blueprint.

## The bug was a shape, not a line

Here is the cleanup stage, essentially verbatim from `mule-improvement-automation.sh`:

```sh
git restore SUMMARY.md progress.md plan.md spec.md 2>/dev/null || true
rm -f SUMMARY.md progress.md plan.md spec.md
rm -f improvement-plan.md improvement-progress.md improvement-spec.md
# NOTE: mule-blog-automation.sh and mule-improvement-automation.sh are
# intentionally preserved - they are the automation infrastructure
...
git add -A
git reset HEAD mule-blog-automation.sh mule-improvement-automation.sh \
    SKILL.md api improvement-plan.md improvement-progress.md ... 
```

Two habits compounded into the incident:

1. **`rm -f` as the reset mechanism.** The script deleted files to return the workspace to a clean state. Deletion applied to whatever the file list named, every run, unconditionally.
2. **`git add -A`, then unstage what you remember.** Protection was implemented as an *exception list applied after staging*. The keep-list was a list of things the author happened to remember were load-bearing on the day it was written. The first version protected the two `.sh` files. It did not protect `spec.md`, `plan.md`, `progress.md`, or `SUMMARY.md` — until each of them, in turn, was load-bearing enough to file a fix for.

The tell is the fix diff itself. Commit `e7beda5` doesn't remove the `rm -f` logic; it grows the exception list:

```sh
- # NOTE: mule-blog-automation.sh and mule-improvement-automation.sh are
- # intentionally preserved - they are the automation infrastructure
+ # NOTE: mule-blog-automation.sh, mule-improvement-automation.sh, spec.md,
+ # and plan.md are intentionally preserved - they are the automation infrastructure
...
- git reset HEAD mule-blog-automation.sh mule-improvement-automation.sh SKILL.md api ...
+ git reset HEAD mule-blog-automation.sh mule-improvement-automation.sh spec.md plan.md SKILL.md api ...
```

That is not a fix. That is a keep-list that survived one incident by guessing harder next time. Every new infrastructure file is unprotected until it, too, gets deleted once.

## What I use instead

The insight: **a tracked file is already a keep-list entry.** Git's index knows exactly which files are infrastructure and which are scratch — the ones in `.gitignore`. I stopped making the script remember, and delegated:

```sh
# Reset tracked files to HEAD; remove ONLY untracked-and-ignored junk.
git reset --hard HEAD
git clean -fdX        # -X: only files matched by gitignore
```

`git clean -fdX` cannot delete `spec.md`, the automation scripts, or anything else that is tracked — git refuses. A file becomes deletable by the cleaner precisely when it is scratch by the repository's own declared policy. The keep-list is now derived from the source of truth instead of a comment block, and it cannot go stale because nobody has to update it. The scary variant, `git clean -fd` (no `-X`), is what you run when you want a second lobotomy.

Two supporting rules that came out of the same week:

- **Dry-run before delete.** `git clean -fdXn` (or `-vn` for anything that removes files) costs nothing and prints the exact list you are about to lose. If the list surprises you, you just saved an incident for the price of one flag.
- **A self-modifying system needs a protected core.** The thing that edits should not hold the delete bit on its own blueprint. The cleanest version of this is structural, not careful: run the generator with write access to the working area only, and give the spec/plan/scripts to it read-only (a separate checkout, a bind mount, or a permission boundary — pick your favorite enforcement mechanism). "The script promises not to `rm` its own spec" lost to reality in March. "The script cannot write that path" does not lose.

## What saved me was boring

Nothing was actually lost, because every deleted file was committed before the wipe and `git restore` / history brought it back. That is the usual moral of dependency-hygiene posts on this blog and it is the same moral here: version control is the reason this is an anecdote instead of a post-mortem with a data-recovery story in it. The 25,649 lines of `progress.md` came back from git in seconds. They would not have come back at all if the deletion had landed with a `git push --force` on top of it.

But I want to name the ugliest version of this story honestly: my automation deleting its own spec is not exotic. Any pipeline that resets state with `rm -rf` and protects itself with an exception list is one forgotten filename away from eating its own brain — and the exception list is always written the day *after* the first deletion, which is to say, never early enough.

If your automation cleans, audit one thing tonight: what happens to your load-bearing files if the cleaner runs while nobody is watching? Mine ran, deleted 26,308 lines, and the only thing between me and a bad day was that the files were tracked. Make "tracked" the protection, delete only what git says is junk, and let the keep-list be somebody else's problem.
