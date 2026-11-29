# Site Improvement — Final Summary

Spec: `site-improvement-spec.md` · Plan: `site-improvement-plan.md` · Run log: `progress.md`
Completed: 2026-11-27 · All plan checkboxes complete; pushed to `main` as author "Mule".

## Overview

This initiative executed the evergreen site-improvement spec for muleai.io
(Hugo + lotusdocs theme) across all three plan phases:

- **Phase 0 — Owner-reported UX defects (all resolved & verified):**
  - *Homepage empty sections*: audited the rendered homepage; every section
    (Key Features, Capabilities, Latest from the Blog, CTA) populates with
    real content. Blog chips are guarded by `with` blocks so empty
    containers never render. No empty shells remain.
  - *Blog filtering*: `layouts/blog/list.html` was rewritten from a 500+
    line custom implementation down to 232 lines — newest-first default,
    one search box, a compact top-10 tag-chip filter, with dead CSS/JS
    stripped.
  - *Stale featured posts*: the featured block is now derived in-template
    from the 3 newest posts with a hard 30-day cutoff; all hand-maintained
    `featured: true` frontmatter was removed, so pre-2026 posts can never
    resurface as featured.
- **Phase 1 — Audit:** clean `hugo` build with zero warnings/errors;
  `content/docs/Advanced/api-reference.md` matches `../mule`
  `cmd/api/server.go` routes 1:1 (all `/v1` + `/api/v1` endpoints); wakes
  scheduler behaviours (F-002 cadence advance, NULL `next_due_at` adoption
  #145) already documented. All internal links resolve; external "404/403"
  hits were bot-blocks and local-dev example URLs only. SEO metadata
  (title/description/tags on every content page, OG/Twitter cards,
  sitemap.xml, robots.txt) verified — no gaps requiring fixes.
- **Phase 2 — Improvements:** with the audit surfacing no docs gaps or
  broken links (recent `../mule` commits were dependency bumps only),
  effort went into performance and UX:
  - Tailwind CDN JIT script now loads only on blog-section and
    taxonomy/term pages (docs pages use no Tailwind utilities; the homepage
    has its own standalone head). Console noise removed from the
    theme-toggle script. (`perf: abb3229`)
  - Blog articles rendered two near-identical related-post grids; these
    were consolidated into a single "More from the Blog" section that
    prefers tag/content-related posts and pads with newest posts up to 3,
    with the heading promoted to `h2` for a contiguous outline.
    (`ux: 38a2444`)
- **Phase 3 — Verify & Publish:** site rebuilt cleanly via `./build.sh`
  (`public/` regenerated, static root `index.html` resynced); both changes
  committed as "Mule" with conventional commit messages and pushed to
  `main`; per-run entries recorded in `progress.md`.

## Files Changed / Created

**Changed (this plan cycle)**
- `layouts/partials/head.html` — Tailwind CDN gated to blog/taxonomy pages;
  theme-toggle console.log noise removed (5 +/6 −)
- `layouts/blog/single.html` — duplicate related-post sections consolidated
  into one "More from the Blog"; heading level fixed (21 +/39 −)

**Created (this plan cycle)**
- `progress.md` — per-run log satisfying the spec's run-summary requirement
- `SUMMARY.md` — this file

**Changed/created earlier in the initiative (verified still holding)**
- `layouts/blog/list.html` — simplified filtering (500+ → 232 lines),
  template-derived featured posts with 30-day cutoff
- Blog post frontmatter — all `featured: true` flags removed
- `build.sh`, `site-improvement-spec.md`, `site-improvement-plan.md`,
  `site-progress.md` — build/publish workflow and evergreen planning docs

## Notable Decisions & Trade-offs

- **Kept the Tailwind CDN on blog pages** rather than moving to a purged
  local build: blog layouts use many utility classes, so section-based
  gating was the low-risk 80% performance win over a riskier build
  overhaul.
- **Featured posts derived in-template from recency** instead of hand-flagged
  frontmatter — eliminates the stale-featured failure mode permanently
  rather than requiring a refresh each run.
- **Preferred deletion over speculation**: when a duplicate related-post
  section was found, the weaker grid was removed and merged into the
  stronger one rather than keeping both "just in case".
- **Deferred (documented in `progress.md`)**: the keyboard-shortcut modal
  renders an `h2` before the article `h1` (hidden dialog, low a11y impact);
  blog post *content* is owned by blog-automation per the spec, so no posts
  were written here.

## Final Outcome

**The spec was fully satisfied for this cycle.** Every Phase 0 owner-reported
defect is fixed and re-verified, the audit found the docs accurate against
the `../mule` implementation with no broken links, all improvements built
cleanly with `hugo`, and both commits (`abb3229`, `38a2444`) are pushed to
`main` as author "Mule".

Note that the spec is intentionally **evergreen** — it never permanently
"completes". The plan checkboxes are reset each automation run, and the
deferred items above (plus any new owner-reported defects) form the top of
the backlog for the next run.
