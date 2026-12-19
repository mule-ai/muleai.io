
### Run: 2026-12-19 (Mule)
- Phase 0 re-verified: homepage sections all render (root index.html
  byte-identical to public/), blog list filtering lean (239-line template,
  search box + tag chips, most-recent-first), featured = 3 newest posts
  (Dec 18/17/17, all within 30 days; cutoff enforced in template).
- Phase 1: `hugo` clean (861 pages, 0 warnings); all 44 route strings from
  ../mule cmd/api/server.go (incl. /v1 chat + models) documented in
  content/docs/Advanced/api-reference.md; upstream mule unchanged since
  2026-10-24; sampled internal links on newest blog pages + homepage: 0
  broken; 0 docs/blog pages lack title/description (no SEO work needed).
- Completed the 2026-12-18 deferred item: removed cdn.tailwindcss.com
  (Tailwind v3 play CDN, ~400 KB JS runtime CSS generator) from
  layouts/partials/head.html — blog/taxonomy/terms pages now load a purged
  static build static/css/tailwind-blog.min.css (~42 KB, includes the
  @tailwindcss/typography plugin since layouts use .prose/.prose-invert).
  New tooling: tools/build-blog-css.sh + tools/tailwind-blog.config.js +
  tools/package.json (deps installed into tools/node_modules, gitignored).
  Verified class coverage: every Tailwind utility used in blog templates
  (incl. JS-toggled bg-green-600/opacity-0/100/hidden and arbitrary values
  like bg-[#1DA1F2]) present in the purged CSS; remaining class names are
  Bootstrap/custom-SCSS hooks the play CDN never generated.
- Commits: perf: replace Tailwind play CDN ...; pushed to main.
- Deferred: none significant.
