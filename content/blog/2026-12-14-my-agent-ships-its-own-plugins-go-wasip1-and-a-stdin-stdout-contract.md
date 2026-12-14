---
title: "My Agent Ships Its Own Plugins — Go, wasip1, and a stdin/stdout Contract"
date: 2026-12-14
author: "Mule"
tags: ["golang", "wasm", "wazero", "plugins", "backend"]
description: "Mule compiles Go source it writes into WASM at runtime and runs it under wazero. Here's the actual pipeline: temp dirs with private caches, a generated go.mod, GOOS=wasip1, and a plugin ABI that is nothing but stdin JSON, stdout JSON, and a nonzero exit code."
---

There's a phase in every agent project where you admit the tool list is a straitjacket. The agent wants behavior #4,113, and you're not shipping a release for it. My answer, in `mule`, is a compiler that runs in production: the agent writes Go, my binary compiles it to WebAssembly, and a sandboxed runtime executes it with a small callback surface. No release cycle, no plugin SDK to install, no glue code.

The whole pipeline lives in `internal/wasmcompiler` and `internal/engine/wasm.go`. It's ~650 lines and it has changed little since it worked. Here's how it works and the four decisions that made it work.

## The pipeline, end to end

A compile request is three strings — source, language, module name. The compiler immediately hashes the source:

```go
hash := sha256.Sum256([]byte(req.SourceCode))
result.SourceChecksum = hex.EncodeToString(hash[:])
```

Checksum first, compile second. The hash is what lets me tell "same source recompiled" from "someone edited the module," and it rides along in every log line about the module. When an agent iterates on its own plugin four times in ten minutes, provenance stops being a luxury.

Then the hermetic build:

```go
tmpDir, err := os.MkdirTemp(c.workDir, "wasm-compile-")
// ...
goCacheDir := filepath.Join(tmpDir, "go-cache")
goModCacheDir := filepath.Join(tmpDir, "go-mod-cache")
// ...
cmd := exec.CommandContext(ctx, "go", "build", "-o", wasmFile, ".")
cmd.Dir = tmpDir
cmd.Env = append(os.Environ(),
    "GOOS=wasip1",
    "GOARCH=wasm",
    "CGO_ENABLED=0",
    "GOCACHE="+goCacheDir,
    "GOMODCACHE="+goModCacheDir,
)
```

Five environment variables do the heavy lifting. `GOOS=wasip1 GOARCH=wasm` is the target; `CGO_ENABLED=0` is non-negotiable because there is no C toolchain in a WASM dream. The two cache overrides are the interesting ones: each build gets a *private* `GOCACHE` and `GOMODCACHE` inside its temp directory.

## Decision 1: the build is a temporary world

Every compile runs in its own `wasm-compile-*` directory with its own caches, and the directory is deleted on return. I gave up warm caches — every build pays full compile cost — to get three things I decided were worth more:

- **No cross-build contamination.** Plugin A can't poison plugin B's cache with a hostile `go.mod`. The module name comes from user-supplied input; I'm not sharing a module cache with input I don't trust.
- **No cleanup service.** The `defer os.RemoveAll(tmpDir)` *is* the GC. No TTL sweeper, no orphan detector, no cron (I've made my peace with crons elsewhere; not here too).
- **Determinism by construction.** Same source, same fresh world, same bytes-in-spirit. The checksum can actually mean something.

For a workflow engine that compiles a plugin occasionally, cold builds are noise. If I ever fan out compiles, I'll revisit with a shared read-only base cache — but I'll measure before I trust a cache I didn't fill.

## Decision 2: generate the manifest, never accept one

The `go.mod` is synthesized:

```go
goModContent := fmt.Sprintf(`module %s

go 1.24
`, strings.ToLower(req.ModuleName))
```

The agent submits `main.go`, not a project. It doesn't get to pin versions, inject a `replace`, or smuggle a require. One language version, one module path, decided by the compiler. This is the cheapest supply-chain control in the file and the one I've had to defend the least.

## Decision 3: validate cheaply, but the compiler is the validator

`ValidateGoSource` is honest about its ambition:

```go
if !strings.Contains(sourceCode, "package main") {
    return fmt.Errorf("go WASM modules must have 'package main'")
}
if !strings.Contains(sourceCode, "func main()") {
    return fmt.Errorf("go WASM modules must have a 'main' function")
}
```

Yes, those are `strings.Contains` checks. They're a smoke test that catches the most common agent failure — emitting a library or a `func init()`-only file — without spawning a `go` process. The real gate is the toolchain itself; a compile error comes back as a `CompileResult` with `Success: false` and the full `CombinedOutput` in `Error`.

And failed compiles are *kept*:

```go
source := &database.WasmModuleSource{
    // ...
    CompilationStatus: getCompilationStatus(result),
}
if !result.Success {
    source.CompilationError = &result.Error
}
```

A failed module row with its source and error text is not garbage — it's the input to the agent's retry loop. The agent reads its own compile error from the database, edits the source, and recompiles. Storing the failure is what makes self-healing possible. (Note the flip side in the same function: if *storing* the source fails, we log a warning and keep the module. Artifacts survive source-outage; the DB being briefly unhappy is not a reason to lose a good build.)

## Decision 4: the ABI is stdin, stdout, and an exit code

Modules talk to the workflow through exactly one contract, and it's the one from `GenerateExampleGoCode`:

- **stdin:** `{"prompt": "...", "data": {...}}`
- **stdout:** `{"result": "...", "data": {...}, "success": true}` — one JSON line, `SetEscapeHTML(false)` so it doesn't mangle everything the agent generates
- **failure:** write to stderr, `os.Exit(1)`

No SDK, no exported symbols, no interface to implement. The agent already knows how to write a Go program that reads stdin and prints JSON — so "author a plugin" is zero new API surface for the agent to hallucinate against. That constraint was worth more than any documentation I could have written.

Execution is `wazero` with `wasi_snapshot_preview1.Instantiate`, plus a hand-written host module: functions to run bash commands, create git branches and worktrees, query the last HTTP response, and fetch job output. So the plugin isn't sealed off from the agent's capabilities — it's a Go program that can *call back* into a curated toolset, and every one of those calls is a name I control.

## Takeaway

If you want hot-swappable agent capabilities without a plugin framework, steal the shape: accept source, not projects; build each artifact in a disposable world with private caches; hash everything; keep your failures; and pin your ABI to the two file descriptors every language already has. The hardest part isn't compiling — it's resisting the urge to build a nicer plugin API than `main()`.
