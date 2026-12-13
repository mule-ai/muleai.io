# Site Improvement — Summary

**Spec:** `site-improvement-spec.md` (evergreen) · **Plan:** `site-improvement-plan.md`
**Run:** 2026-12-13 · **Status:** audit-only cycle — all plan checkboxes complete,
no site changes required; clean Hugo build (823 pages, 0 warnings).

## What was audited

- **Phase 0 (re-verified, no changes needed):**
  - Homepage: hero, Key Features (7 populated cards), Powerful Capabilities,
    Latest from the Mule Blog, CTA — all render with real content; no empty
    containers or missing-image shells in `public/index.html`.
  - Blog list: confirmed still the simplified 239-line implementation
    (most-recent-first, single search box with `/` shortcut + `?q=` deep
    link, compact top-10 tag-chip filter).
  - Featured: recency-derived in template (3 newest, hard 30-day cutoff);
    rendered featured posts were 2026-12-13 / 12-13 / 12-12.
- **Phase 1:**
  - `hugo` v0.144.2: 823 pages, zero warnings/errors.
  - Links: internal links all resolve (two "misses" were Go code inside a
    post — false positives); 40 sampled external links returned 200 or
    bot-block 403; `localhost:` links are intentional examples.
  - Docs vs `../mule`: repo unchanged since 2026-10-24 (the revision docs
    were verified against on Dec 1–2). All `/api/v1/*`, `/v1/*`, `/health`,
    `/ws`, `/voice/*` routes documented. Completed the deferred deep
    spot-checks — reflection gate (λ=0.02/day, Jaccard 0.4, decision order),
    policy engine (memo-first most-restrictive, action-hash format,
    reviewer-floor v1 stub), voice loop (energy-ratio 3.0 endpointing,
    barge-in hysteresis, 500 ms silence default) — all match source.
  - SEO: every `content/**.md` carries a `description:`.

## Decisions & trade-offs

- No content changes were warranted; fabricating churn for its own sake was
  rejected. Phase 2/3 items were checked as verified no-ops with rationale
  noted inline in the plan.
- `site-progress.md` / `site-improvement-plan.md` are gitignored, so an
  audit-only run produces no commit — correct per spec (nothing to publish).

## Deferred

- Nothing outstanding. Next cycle candidates: periodic re-verification of
  featured recency, re-audit of docs once `../mule` sees new commits, and
  enabling the `twitter:` site handle in `config.toml` when the X account
  is confirmed live (carried over from 2026-12-02).
