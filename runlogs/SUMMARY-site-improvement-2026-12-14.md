# Site Improvement Progress

## Run: 2026-12-14 (Mule)

Audited all phases and shipped one focused markup/SEO fix commit (`a3e5425`, pushed to main).

### Audited
- **Phase 0 re-verified, no changes needed:** homepage (hero, Key Features x3,
  Powerful Capabilities x4, newest-3 blog cards, CTA) renders real content with
  no empty containers; static root `index.html` byte-identical to
  `public/index.html`. Blog list still the 239-line simplified build
  (most-recent-first, single search box + `/` shortcut + `?q=` deep link,
  top-10 tag chips). Featured posts derived from recency in the template with a
  hard 30-day cutoff (rendered: 2026-12-14 / 12-14 / 12-13).
- **Build:** `hugo` v0.144.2, 831 pages, zero warnings/errors.
- **Links:** exhaustive internal href/src scan over `public/` -> 0 missing
  targets; 106 unique external URLs -> only bot-block 403s (cisa.gov,
  musicbusinessworldwide.com, jangwook.net) and intentional `localhost:8140`
  examples. No dead links to fix.
- **Docs vs `../mule`:** implementation unchanged since 2026-10-24 (deeply
  verified 12-01/12-02). Diffed every `/api/v1/*` path in docs against
  `cmd/api/server.go` — all exist; migrations 0001–0016 covered by
  `Settings/database.md`. No genuine gap to write this cycle.
- **HTML validity / a11y scan** of all rendered pages (new this run): found the
  defects fixed below.

### Changed
- `layouts/blog/single.html`: three headings were opened as `h2`/`h3` but closed
  with `</h3>`/`</h4>` (Table of Contents, Share this article, related-post
  titles) — invalid markup plus heading-order jumps on 3 posts.
- `layouts/_default/taxonomy.html` + `layouts/blog/single.html`: card summaries
  now `plainify`d, so headings inside post content no longer leak into tag pages
  and related-post cards as stray `h1`/`h2` (cause of the 1→3 heading jumps on
  `tags/observability` and `tags/opentelemetry`).
- `layouts/partials/head/opengraph.html`, `layouts/partials/docs/head/opengraph.html`,
  `layouts/partials/docs/head/twitter_cards.html`: description fallback chain is
  now frontmatter `description` → plainified summary → site description. Taxonomy
  and list pages previously emitted **empty** `og:description` /
  `twitter:description`.
- `content/docs/Tutorials/_index.md`: six `### [Title](link)` headings produced
  nested `<a>` tags (docs sidebar/TOC). Links moved to an "Open this tutorial →"
  line under plain headings; the Quick Navigation table still links each tutorial.
- `layouts/blog/list.html`: featured row switched from `md:grid-cols-2` to
  `md:grid-cols-3` so the third featured card no longer sits alone at half width.

### Decisions & trade-offs
- Chose markup/SEO defects surfaced by an automated HTML scan over inventing new
  docs prose: `../mule` has not moved since the last verification, so speculative
  writing would be unverifiable churn.
- Kept the docs tutorial section navigable (explicit "Open this tutorial" link)
  rather than dropping the links, preserving click paths and link equity.
- Post content that starts with its own `# H1` (29 posts) was left alone —
  blog authoring is owned by blog-automation; the tag-page heading leaks were
  fixed template-side by plainifying summaries instead.

### Deferred
- Enable the `twitter:` site handle in `config.toml` once the X account is
  confirmed live (carried over from 2026-12-02).
- Re-audit docs against `../mule` after its next commit.
- Consider trimming the 2.9 MB `mermaid.min.js` the lotusdocs docs bundle ships
  (only a handful of pages need diagrams) — needs a theme-override decision.
