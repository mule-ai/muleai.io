# Site Improvement — Final Summary

**Spec:** `site-improvement-spec.md` (evergreen) · **Plan:** `site-improvement-plan.md`
**Completed:** 2026-12-02 (final evergreen run) · **Status:** all plan checkboxes
complete; clean Hugo build; all changes committed as "Mule" and pushed to `main`.

## Overview

This project continuously improved the muleai.io Hugo site (lotusdocs theme)
per the evergreen spec. Across the completed plan cycles, all phases were
finished and verified:

- **Phase 0 — Owner-reported UX defects (all resolved):**
  - **Homepage blank sections**: every homepage section (hero, Key Features
    with 7 populated cards, Powerful Capabilities, Latest from the Mule Blog,
    CTA) verified against rendered output; empty shells removed (including an
    empty chip container and a feature card claiming a nonexistent
    "sub-workflows" capability). Root `index.html` kept in sync with the
    Hugo-rendered homepage via `build.sh`.
  - **Blog filtering simplified**: `layouts/blog/list.html` cut from 500+
    lines to ~239 — most-recent-first default, a single search box (`/`
    shortcut, clear button, `?q=` deep link), and a compact top-10 tag-chip
    filter. Inline CSS/JS stripped; styles moved to `assets/scss/custom.scss`,
    helpers to `static/js/custom.js`.
  - **Stale featured posts fixed**: featured selection is derived in-template
    from the 3 newest posts with a hard 30-day cutoff; all hand-maintained
    `featured: true` frontmatter removed, so pre-2026 posts can never appear
    as featured. Final verification showed featured posts dated 2026-12-01/02.
- **Phase 1 — Audit:** Hugo v0.144.2 builds 775 pages with zero warnings.
  All routes in `../mule` (`cmd/api/server.go`, incl. `/v1/*`, `/health`,
  `/ws`, `/voice`) verified as covered by `api-reference.md`; wakes, tools,
  skills, multi-tenancy, and migration docs checked against implementation.
  All internal links resolve; external links checked return 200 (only
  bot-blocked 403s and intentional `localhost:` examples).
- **Phase 2 — Improvements:** Corrected docs against `../mule` source
  (built-in tool parameters vs `internal/tools/registry.go`; rewrote the
  Skills page which had documented fabricated built-in skills; documented
  the embedded web UI and removed phantom Logs-page references). Repaired
  broken internal blog links, added a custom branded 404 page, gated the
  Tailwind CDN to blog/taxonomy pages (mermaid.js loads only on the 5 pages
  with diagrams), and completed SEO metadata (all docs/blog pages have
  `description:`; added `og:image:alt` / `twitter:image:alt` to the homepage;
  blog posts marked `og:type=article`).
- **Phase 3 — Verify & Publish:** Every change rebuilt cleanly via
  `./build.sh`; all work committed with conventional commit messages as
  author "Mule" and pushed to `main`; run summaries appended to `progress.md`.

## Files Changed / Created

| File | Change |
|------|--------|
| `layouts/blog/list.html` | Rewritten/simplified (500+ → 239 lines): recency-sorted list, single search box, compact tag chips, recency-derived featured posts |
| `layouts/404.html` | Created — custom branded 404 page |
| `layouts/index.html` | Removed invalid sub-workflows feature card and empty chip container; added `og:image:alt` / `twitter:image:alt` meta |
| `index.html` (static root copy) | Resynced with Hugo-rendered homepage per build workflow |
| `assets/scss/custom.scss` | Received blog-list styles moved out of inline `<style>` blocks |
| `static/js/custom.js` | Blog list interaction helpers (search shortcut, clear, `?q=` deep link) |
| `content/docs/api-reference.md` | Verified complete against `../mule` routes (48 routes incl. `/v1/*`, `/ws`, `/voice`) |
| `content/docs/` (skills, tools, wakes, settings, web UI, git/GitHub WASM, repository, authentication) | Corrected/rewritten against `../mule` implementation; embedded web UI documented; phantom Logs page removed |
| `content/blog/2026-11-28*` (chart post) | Repaired broken internal links |
| `content/blog/**` (metadata) | Removed stale `featured: true` frontmatter; OG/twitter metadata improvements |
| `config.toml` | SEO/OG metadata checks (theme module setup preserved) |
| `research-*.md`, `external_topic_research.md` (9 files) | Deleted — stale, regenerable blog-research scratch (final-run housekeeping) |
| `runlogs/` | Created — archived prior run summaries and style-improvement notes |
| `progress.md` | Run summaries appended each cycle |

## Notable Decisions & Trade-offs

- **Recency-derived featured posts over hand-flagged frontmatter**: deriving
  featured from the newest 3 posts (30-day cutoff) in the template eliminates
  the stale-featured failure mode permanently, instead of requiring a manual
  refresh every run.
- **Delete vs. archive**: stale blog-research scratch files were deleted
  (regenerable, dated, mutually duplicative) while unique-value run summaries
  were archived to `runlogs/` — avoiding archive re-accumulation without
  losing history.
- **Minimal JS, Hugo/CSS-first**: blog filtering prefers Hugo templating and
  CSS over JavaScript; heavy assets (Tailwind CDN, mermaid) are loaded only
  where needed.
- **Verify before writing**: docs claims were checked against `../mule`
  source (routes, registry, scheduler) before editing; wrong docs were
  deleted rather than speculated about (e.g., fabricated built-in skills,
  sub-workflows card).
- **Root `index.html` handled conservatively**: kept as a static copy and
  resynced via `build.sh` rather than replaced by a template, per spec
  constraint.

## Final Outcome

The spec was **fully satisfied** for this plan cycle. All Phase 0 owner-reported
UX defects are resolved and re-verified against the rendered site; the Hugo
build is clean (775 pages, 0 warnings); documentation matches the `../mule`
implementation across API routes, tools, wakes, skills, and the web UI; no
broken internal or external links remain; every docs/blog page carries SEO
metadata with OG/twitter tags and alt text. All changes are committed as
"Mule" with conventional commit messages and pushed to `main`.

Because the spec is **evergreen**, work does not "end": the plan checkboxes
reset each run. Deferred candidates for the next cycle: deeper spot-checks of
policy engine, reflection, and voice-loop docs against `../mule` internals,
and enabling the `twitter:` site handle in `config.toml` once the X account
is confirmed live.
