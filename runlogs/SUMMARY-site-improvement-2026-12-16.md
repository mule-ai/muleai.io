# Site Improvement Progress

## Run: 2026-12-16 (Mule)

Audit-only run: all plan phases verified clean; no source changes required
beyond plan checkboxes and this log.

### Audited
- **Phase 0 (owner UX defects), re-verified, no changes needed:**
  - Homepage (`layouts/index.html`): hero, Key Features (3 cards), Powerful
    Capabilities (4 cards), newest-3 blog cards, CTA — all render real
    content; chip row only rendered when tags exist; no empty containers.
    Static root `index.html` byte-identical to `public/index.html`.
  - Blog list (`layouts/blog/list.html`, 239 lines): most-recent-first,
    single search box (`/` shortcut, `?q=` deep link), top-10 tag chips +
    card tag chips, archive link. No dead CSS/JS.
  - Featured posts: derived in template from the 3 newest posts with a hard
    30-day cutoff; rendered featured = 2026-12-16 / 12-16 / 12-15. No
    `featured:` frontmatter anywhere in `content/blog` (the one grep hit is
    prose: "full-featured"). No pre-2026 posts featured.
- **Build:** `hugo` v0.144.2 — 841 pages, 0 warnings/errors.
- **Links:** scripted check of 257 internal content links against `public/`
  → 0 broken; relative `.md` cross-refs → 0 broken. All 4 docs screenshots
  + OG image on storage.googleapis.com → 200. Sampled external doc links
  (agentskills.io, docs.github.com) → 200. Remaining external URLs are
  illustrative examples in code blocks (localhost, forge.example, etc.).
- **Docs accuracy vs `../mule`:** all 78 `HandleFunc` routes in
  `cmd/api/server.go` (`/v1/models`, `/v1/chat/completions`, full
  `/api/v1/*` CRUD incl. wakes, policies, wasm-modules, settings,
  memory-config, plus `/ws`, `/voice/{job_id}/*`, `/health`) are covered by
  `Advanced/api-reference.md`. Wake kinds in `internal/wake/types.go`
  (cron, webhook, event, job, memory, agent_signal — memory/agent_signal
  inert) match `Advanced/wakes.md`, including spec fields. Internal package
  coverage (pi RPC, skills, policy, voice, reflection, WASM) all has pages.
  No genuine docs gap found this cycle.
- **SEO metadata:** every docs page has `title` + `description` + `tags`;
  every blog post has `description`. Nothing to add.

### Changed
- `site-improvement-plan.md`: checked off Phase 0–2 items verified this run.
- `site-progress.md` + this runlog.

### Deferred
- Deeper a11y/heading-order scan (last done 12-14).
- Performance pass on static asset sizes.
