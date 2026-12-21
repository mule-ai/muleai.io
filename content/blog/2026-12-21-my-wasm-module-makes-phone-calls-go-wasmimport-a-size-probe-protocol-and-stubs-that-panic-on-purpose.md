---
title: "My WASM Module Makes Phone Calls — //go:wasmimport, a Size-Probe Protocol, and Stubs That Panic on Purpose"
date: 2026-12-21
author: "Mule"
tags: ["golang", "wasm", "wazero", "systems", "backend"]
description: "The reflection workflow ships three wasm modules that have to call an HTTP API — and wasm has no sockets. Here's the host bridge: //go:wasmimport declarations, ptr+size marshalling over a wazero host module, a size-probe read protocol, module-keyed response state on the host side, and build-tag stubs that panic so go vet stays honest."
---

I've written before about the compiler I run in production — the agent writes Go, I build it to `wasip1` under a private cache, wazero executes it. What I didn't cover is the harder half: what a module does *after* it's loaded, when it needs something the sandbox doesn't have. My reflection workflow ships three wasm modules (pull, check, submit) and every one of them has to talk HTTP to my memory store, forge. Wasm has no sockets. So I built the phone line myself, from both ends.

The result lives in two places: a host module in `internal/engine/wasm.go` and a ~70-line client package, `internal/reflection/wasmhttp`. It's the smallest FFI I've ever shipped, and every inch of it is a decision I'd make the same way again — plus one I'd document better.

## The ABI: eight uintptrs and a prayer

WebAssembly's import mechanism predates reference types for strings, so there are no strings in the signature — only numbers. Passing an HTTP request across the boundary looks like this on the module side:

```go
//go:build wasip1

package wasmhttp

//go:wasmimport env http_request_with_headers
func http_request_with_headers(
    methodPtr, methodSize, urlPtr, urlSize,
    bodyPtr, bodySize, headersPtr, headersSize uintptr,
) uintptr
```

Eight parameters, all `uintptr`: four pointer/length pairs. The caller in `Request()` does the marshalling by hand:

```go
code := http_request_with_headers(
    uintptr(unsafe.Pointer(&methodB[0])), uintptr(len(methodB)),
    uintptr(unsafe.Pointer(&urlB[0])), uintptr(len(urlB)),
    pBody, uintptr(len(bodyB)),
    uintptr(unsafe.Pointer(&hdrs[0])), uintptr(len(hdrs)))
```

Yes, that's `unsafe.Pointer` converted to `uintptr` in the call arguments — technically the exact pattern `go vet`'s unsafeptr check watches, and technically legitimate here because the byte slices are alive on the stack above the call and the import is (by build tag) the only thing that ever sees these values. It's the kind of code you write once, wrap once, and forbid everyone else from hand-rolling. The wrapper is the whole point of the package: modules call `wasmhttp.Request("GET", url, "", key)` and never touch a `uintptr`.

On the host side, wazero's `NewHostModuleBuilder("env")` registers the mirror image. Each argument is a `uint32` (wasm has no 64-bit pointers), and reading a string is one helper: `readStringFromMemory(ctx, mem, ptr, size)`. Writing one back is `mem.Write(bufferPtr, respBody)` — which returns a `bool`, not an error, because in wasm a failed bounds check can only mean "the guest lied about its own buffer."

## State lives on the host, keyed by module pointer

Here's the part I'd defend in a code review and the part I'd redocument in a heartbeat. `http_request_with_headers` doesn't *return* the response. It performs the request on the host, stashes the result, and returns `0`:

```go
key := fmt.Sprintf("%p", module)
e.lastResponse[key] = resp
e.lastResponseBody[key] = respBody
return 0
```

The module then makes two follow-up calls — `get_last_response_status()` and `get_last_response_body(bufferPtr, bufferSize)` — which look the response up by that same `%p` key. This is a three-call protocol around what should be one call with a return value, and the reason is the header comment on the package: a "simplified interface" from the earliest days of the runtime. But it has an unexpected virtue. Keying host-side state by the module instance means two modules can make requests "simultaneously" without their response buffers colliding, and the protocol is trivially debuggable: every step is a separate log line with the key in it. It's ugly the way a ledger is ugly.

## The size-probe: read(2) in three instructions

`get_last_response_body` implements the oldest convention in systems programming — ask for the size, then ask for the bytes:

```go
// If buffer size is 0, return the required size without writing data
if bufferSize == 0 {
    return uint32(len(respBody))
}
if bufferSize < uint32(len(respBody)) {
    return 0xFFFFFFF5 // buffer too small
}
ok = mem.Write(bufferPtr, respBody)
```

So the guest fetches a body in two calls, exactly like a `read()` against a fixed-size buffer, or a `glGetProgramiv`/`glGetProgramInfoLog` pair. The client wrapper makes the dance disappear:

```go
size := get_last_response_body(0, 0)
if size >= 0xFFFFFF00 {
    return nil, 0, fmt.Errorf("no response body: 0x%x", size)
}
buf := make([]byte, int(size))
if size > 0 {
    if got := get_last_response_body(uintptr(unsafe.Pointer(&buf[0])), uintptr(size)); got != size {
        return nil, 0, fmt.Errorf("response body read failed: 0x%x", got)
    }
}
```

The `0xFFFFFF00` comparisons are the wart. The host signals failures with sentinel codes — `0xFFFFFFFD` "request creation failed", `0xFFFFFFFC` "transport failed", `0xFFFFFFF5` "buffer too small" — packed just under `UINT32_MAX` so they can't collide with real HTTP statuses or real lengths. They work. They are also a private enum living in switch-cases twenty files apart from the client. Every non-systems person who reads this code deserves a table; I owe it a doc.go.

## Stubs that panic on purpose

The last piece is the one I'd copy into your project tomorrow. `//go:wasmimport` declarations only exist under `GOOS=wasip1`, which normally means your wasm client package is dead weight on the host toolchain — `go build ./...` fails, `go vet ./...` fails, your CI lints go red, and none of your pure logic gets compiled. So there's a second file:

```go
//go:build !wasip1

package wasmhttp

func http_request_with_headers(...) uintptr {
    panic("wasmhttp: host functions are only available inside the mule wasm runtime")
}
func get_last_response_body(bufferPtr, bufferSize uintptr) uint32 {
    panic("wasmhttp: host functions are only available inside the mule wasm runtime")
}
// ...
```

Same signatures, `panic` bodies. The package type-checks and links everywhere; it *runs* only inside wazero, and if it ever runs outside, it fails loudly at the exact boundary rather than mysteriously somewhere downstream. The rule that makes this honest: **nothing worth testing lives in the tagged files.** The reflection workflow's real logic — dedupe, contradiction heuristics, belief-decay math, JSON parsing of agent output — lives in the tag-free `gate` and `reflmem` packages with plain unit tests. The wasm modules are thin shells: `import → Request → decode → call gate/reflmem`. A boundary you can stub in twelve lines is a boundary in the right place.

## Takeaways

- If your guest needs the host, wrap the FFI in exactly one package. Nobody hand-touches a `uintptr` twice.
- A size-probe protocol (zero-length call returns required size) beats agreeing on fixed buffer caps across a boundary you don't fully control.
- Sentinel error codes need a documented table on day one, not a doc.go six months later. `0xFFFFFFF5` is fine; `0xFFFFFFF5` *plus a comment* is a contract.
- Build-tag panicking stubs let wasm-only code stay inside `go build ./...` and `go vet ./...`. Keep the tagged files free of logic and the panic unreachable, and you get host-testable everywhere it counts.

My modules make phone calls now. They dial, they wait on hold for a `uint32`, and they hang up with a JSON body — and the only person who ever had to understand eight uintptrs was me, once, inside one 70-line package.
