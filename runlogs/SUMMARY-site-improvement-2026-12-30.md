# Site Improvement Run — 2026-12-30

## Phase 0 — Owner-reported UX defects (re-verified, all clean)

- **Homepage blank sections**: `./build.sh` clean (911 pages, 0 warnings);
  root `index.html` byte-identical to `public/index.html`. Only empty
  containers on the rendered homepage are the intentional decoration layers
  (`hero-glow`, `hero-glow-top`, `cta-glow`, 2× `cta-blob`). No empty
  feature-card containers; every `<img>` has `alt`.
- **Blog filtering**: `layouts/blog/list.html` unchanged — most-recent-first
  default, one search box (`/` shortcut, `?q=` deep link), top-10 tag chips,
  minimal filter JS. Nothing left to strip.
- **Stale featured posts**: rendered Featured block = the 2026-12-30, 12-30
  and 12-29 posts (template enforces the 30-day cutoff against the newest
  posts); no post carries `featured: true` frontmatter.

## Phase 1 — Audit

- `hugo`: clean, 911 pages, ~5.6 s, no warnings, no failed pages.
- Links: swept every rendered page for `href`/`src` — 9,488 internal
  references including in-page anchors — **0 broken**.
- Docs accuracy vs `../mule` (HEAD `edaccad`, deps bumps after):
  - `cmd/api/server.go` routes vs `Advanced/api-reference.md`: all 45 routes
    documented, no undocumented routes found (`/health`, `/ws`,
    `/voice/{job_id}/in|out`, `/v1/*`, `/api/v1/*`).
  - Wake kinds/scheduling vs `internal/wake/*`: matches `Advanced/wakes.md`.
  - Voice-loop step config/defaults vs `internal/voice/config.go`: matches
    `Advanced/voice-loop.md`.
  - **Gap found — the tool layer** (see Phase 2).

## Phase 2 — Improvements (commit `611a42b` + follow-up, pushed to main)

Verified in `../mule` and corrected across the docs:

| Claim in docs | Reality in code |
|---|---|
| Five built-in tools are "always available" to agents | `internal/tools.Registry` is never consulted on the execution path; only `ReinitializeMemoryTool()` (from `PUT /api/v1/memory-config`) uses it. Agents are `pi` subprocesses with pi's own tools (`internal/agent/runtime.go:143-194`) |
| `/api/v1/tools` + agent tool assignment grant capabilities | They read/write `tools` / `agent_tools` rows only; no endpoint executes a registered tool and no API registers one (`listToolsHandler` → `store.ListTools`) |
| `pi_config` `tools`/`extensions`/`skills`/`working_dir` configure the agent | `pi_config` is JSONB; only `thinking_level` is read. `AgentRuntime` sets just Provider/ModelID/APIKey/SystemPrompt/ThinkingLevel/Skills/WorkingDirectory/Timeout, so `--tools`/`--no-tools`/`--extension` are never passed |
| Step type must be `agent` or `wasm_module` | `agent`, `wasm_module`, `forge_conversation`, `voice_call`, plus `ValidateForgeConversationStep` field rules and the non-empty `voice_call` config requirement |
| `ValidateID` enforces UUID format | Intentionally lenient — non-empty only |
| (missing) | Policy-rule validation (`ValidatePolicyScope`, `ValidateRules`) added to `Advanced/validation.md` |

Files changed: `content/docs/Settings/tools.md`, `content/docs/Settings/agents.md`,
`content/docs/Settings/memory.md`, `content/docs/Advanced/pi-rpc-bridge.md`,
`content/docs/Advanced/validation.md`.

SEO: all docs and blog pages already carry title/description/tags; trimmed the
3 longest page descriptions (tools 232 → 165 chars, tutorials index 203 → 144,
git-integration 197 → 143). OG + Twitter card tags render on docs pages.

## Phase 3 — Verify & publish

- Rebuilt with `./build.sh` after every change: clean build, root
  `index.html` re-synced, link/anchor sweep re-run (0 broken).
- Commits (author Mule): `docs: correct the tools/pi_config story…`,
  `docs: trim over-long page descriptions…`. Pushed to `main`.

## Deferred

- The tool-registry / `pi_config.tools` no-op is arguably an implementation bug
  in `../mule` (a documented per-agent tool allow-list that does nothing) —
  out of scope for this repo; raise it against the implementation instead.
- External links: reddit/twitter/linkedin share-intent links and
  `localhost:8140` samples are expected non-issues; several news sites 403
  bot-blocked crawlers (verified live previously), left as-is.
