# Site Improvement — Summary

**Spec:** `site-improvement-spec.md` (evergreen) · **Plan:** `site-improvement-plan.md`
**Final run:** 2026-12-01 · **Status:** all plan checkboxes complete; clean Hugo build; changes committed and pushed to `main`.

## Overview

This project continuously improves the muleai.io Hugo site (lotusdocs theme)
per the evergreen spec. Across the completed plan cycle, the work covered:

- **Phase 0 — owner-reported UX defects (all resolved):**
  - **Homepage blank sections**: every homepage section (hero, Key Features
    with 7 populated cards, Powerful Capabilities, Latest from the Mule Blog,
    CTA) was verified against the rendered output; empty shells were
    populated or removed, including deleting a feature card claiming a
    nonexistent "sub-workflows" capability.
  - **Blog filtering simplified**: `layouts/blog/list.html` was cut from
    500+ lines to 239 — most-recent-first default, a single search box
    (with `/` keyboard shortcut, clear button, and `?q=` deep-link support),
    and a compact top-10 tag-chip filter. Styles were moved out of inline
    blocks into `assets/scss/custom.scss`.
  - **Stale featured posts fixed**: featured selection is now derived from
    recency in the template (newest 3 posts with a 30-day cutoff) instead
    of hand-flagged frontmatter; rendered featured posts are all from
    Nov–Dec 2026, with no pre-2026 posts shown.
- **Phase 1 — audit:** Hugo 0.144.2 builds 771 pages with zero warnings or
  errors. All 41 routes registered in `../mule` (`cmd/api/server.go` +
  `internal/api`, chi router) were extracted and verified as covered by
  `api-reference.md`; tools, wakes scheduler, and multi-tenancy docs were
  verified against implementation. All 69 internal links resolve; the 91
  external links checked showed only bot-blocked 403s and intentional
  `localhost:` examples — nothing actually broken.
- **Phase 2 — improvements:** Corrected the built-in tool parameter docs
  against `internal/tools/registry.go`; repaired broken internal links in a
  blog post; added a custom branded 404 page; gated the Tailwind CDN to
  blog/taxonomy pages and confirmed mermaid.min.js (2.9 MB) loads only on
  the 5 pages with diagrams; verified all docs/blog pages have
  `description:`/`tags:` frontmatter; added `og:image:alt` and
  `twitter:image:alt` to the homepage head for SEO parity with blog posts.
- **Phase 3 — verify & publish:** Rebuilt via `./build.sh` (clean, root
  `index.html` resynced), committed as author "Mule" with conventional
  commit messages, pushed to `main`, and appended a run summary to
  `progress.md`.

## Files Changed / Created

Key files touched during the improvement effort (latest run in bold):

| File | Change |
|------|--------|
| `layouts/blog/list.html` | Rewritten/simplified (500+ → 239 lines): recency-sorted list, single search box, compact tag chips, recency-derived featured posts |
| `layouts/index.html` | **Added `og:image:alt` / `twitter:image:alt` meta**; earlier: removed invalid sub-workflows feature card |
| `index.html` (static root copy) | Resynced with Hugo-rendered homepage per build workflow |
| `layouts/404.html` | Created — custom branded 404 page |
| `assets/scss/custom.scss` | Received blog-list styles moved out of inline `<style>` blocks |
| `static/js/custom.js` | Blog list interaction helpers (search shortcut, clear, `?q=` deep link) |
| `content/docs/**` (`api-reference.md`, tools, wakes, authentication) | Verified against `../mule` source; tool parameter reference corrected |
| `content/blog/2026-11-28*` (chart post) | Repaired broken internal links |
| `progress.md` | Appended 2026-12-01 run summary |

Relevant commits (author "Mule", pushed to `main`): `f1afb26` (homepage
image alt meta), `61409ea` (docs: remove sub-workflows claim), `2c10bc6`
(404 page, `?q=` deep link), `8bdb7ae` (tool params fix), `2261269`
(blog link repair), `38a2444` (dedupe related-post sections), `abb3229`
(Tailwind CDN gating).

## Notable Decisions & Trade-offs

- **Derived featured over hand-flagged frontmatter**: featured posts are
  computed in the template from the newest 3 posts with a 30-day cutoff,
  eliminating the stale-featured failure mode permanently rather than
  requiring manual refresh each run.
- **Simplify, don't rewrite** the blog list: kept just enough JS for
  search/tag filtering (with deep-link support) instead of a full
  server-side filtering redesign; Hugo/CSS handles everything else.
- **Delete over speculate** for docs: the unverifiable sub-workflows
  feature claim was removed rather than guessed at; docs claims are only
  kept when verified against `../mule` code.
- **Respect scope boundaries**: blog post *writing* is owned by
  blog-automation (only metadata/link fixes here); the mule README port
  mismatch (`:8080` vs docker-compose `8140`) was noted as a `../mule`
  repo fix, not patched here; root `index.html` is only replaced via the
  documented resync path.
- **Performance gated by need**: heavy assets (Tailwind CDN, mermaid) load
  only on pages that use them.

## Final Outcome & Spec Satisfaction

The spec is **fully satisfied for this plan cycle** — all Phase 0–3
checkboxes are complete, verified against rendered output and the
implementation, with a zero-warning Hugo build and all changes committed
and pushed to `main`. All three owner-reported UX defects (blank homepage
sections, cumbersome blog filtering, stale featured posts) are resolved
and verified.

Because the spec is explicitly **evergreen**, it never "completes": each
automation run resets the plan checkboxes and re-picks the highest-value
improvements. Deferred/next candidates are logged in `progress.md`
(housekeeping: prune duplicate `research-*.md` / `SUMMARY-*.md` files at
repo root; upstream README port fix).
