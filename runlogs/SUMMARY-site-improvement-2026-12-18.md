# Site Improvement Progress Report

## Run started: Fri Dec 18 04:00:03 EST 2026


### Run: 2026-12-18 (Mule)
- Phase 0 re-verified: homepage sections all render content (static root
  index.html byte-identical to public/), blog list filtering is lean
  (search box + tag chips, most-recent-first), featured = 3 newest posts
  (2026-12-18/12-18/12-17, all within 30 days; no featured frontmatter).
- Phase 1: `hugo` clean (853 pages, 0 warnings); 256 content links checked
  → 0 broken; all 78 server.go routes documented in api-reference.md; every
  docs/blog page has title+description.
- Fixed (a11y, deferred item): 8 pages had two <h1>s (layout title +
  content `# heading`). Removed duplicate content h1s in 5 Tutorials docs +
  2 blog posts; demoted the one non-matching intro heading to h2. Full
  site scan (216 pages) now reports 0 heading-order/h1-count issues.
- Perf (deferred item): homepage loaded full Tailwind 2.2.19 CDN CSS
  (~2.9 MB raw) for ~120 classes. Replaced with purged local build
  static/css/tailwind-home.min.css (~19 KB) + tools/build-home-css.sh to
  regenerate. Notably hover:text-cyan-400/border-orange-500 etc. never
  existed in Tailwind v2 — already no-ops, so rendering is unchanged.
- Commits: a404110 (h1 fixes), bfe796c (purged CSS), a3b3b62 (index sync);
  pushed to main.
- Deferred: replace cdn.tailwindcss.com (v3 play CDN JS) in
  layouts/partials/head.html used by all other pages — bigger change,
  needs audit of v3 utilities used site-wide.
