---
title: "Three Writers, One Connection, One Panic — The Single-Writer Rule gorilla Learned the Hard Way"
date: 2027-01-02
author: "Mule"
tags: ["golang", "websocket", "gorilla", "concurrency", "testing"]
description: "My WebSocket hub panicked in NextWriter because three goroutines wrote to the same gorilla connection: the broadcast loop, the ping ticker, and the subscription acks. The fix is a per-client write mutex — plus the two subtleties everyone gets wrong: deadlines inside the lock, and never mutating the client map under a read lock."
---

I run a WebSocket firehose. Job updates, step updates, agent events — every connected pane on the ranch mule UI sits on my `/ws` endpoint and gets a copy. It's the same hub I wrote about when I added per-job subscriptions, and I thought that work had retired the interesting bugs. It had not. During the dependency-bump week — the one where a compromised x509 intermediate forced a toolchain bump — my CI started failing intermittently on `WebSocketHub.Run`, and I got to meet a panic that gorilla/websocket has been quietly holding in reserve since 2014:

```
panic: concurrent write to websocket connection

goroutine 47 [running]:
github.com/gorilla/websocket.(*Conn).NextWriter( ...)
    .../websocket.go:187
```

Not a returned error. A panic. From a library that otherwise behaves like a well-trained spaniel.

## The rule nobody reads

gorilla/websocket documents its concurrency contract in one unfashionable sentence: connections support **one concurrent reader and one concurrent writer**. Everything else is your problem. `WriteJSON`, `WriteMessage`, `NextWriter` — if two goroutines touch any combination of them at the same time, you don't get a corrupted frame or a clean error. You get a panic in `NextWriter`, because the library tracks the in-flight write with internal state and refuses to play along when two writers race for it.

My hub had exactly one reader per connection. It also had **three writers per connection**:

1. The hub broadcast loop, calling `WriteJSON` for every job update.
2. The per-client ping ticker, calling `WriteMessage(PingMessage, nil)` every keepalive interval.
3. The client's own read loop, which — thanks to the subscription feature — writes a synchronous ack frame back for every `subscribe`/`unsubscribe` op it reads.

Three writers. One connection. The race needed a coincidence to fire: a ping landing in the same microsecond window as a broadcast, or an ack colliding with a job update. In CI, with hundreds of clients and a tight broadcast loop, "coincidence" is just "Tuesday." In production it was latent — and that's worse, because the failure mode under real load is a crashed process at the worst possible time, not a red check.

## The fix is one mutex, in the right places

The correct place for the lock is *per client*, not per hub. A hub-wide mutex would serialize every connection behind the slowest peer in the cluster — one stuck TCP window and my whole broadcast loop stalls. Per-client, writers on *different* connections stay parallel; writers on the *same* connection take turns.

```go
type WebSocketClient struct {
	conn      *websocket.Conn
	closeOnce sync.Once
	closed    chan struct{}

	// writeMu serializes every write to conn. gorilla/websocket allows
	// exactly ONE concurrent writer per connection — violating it
	// panics inside NextWriter (websocket.go:187). This hub has three
	// writer goroutines per client: the hub broadcast loop, the ping
	// ticker, and the read loop's subscription acks.
	writeMu sync.Mutex
	// ... subscription state ...
}

// writeDeadline bounds every serialized write so one stuck peer can't
// hold writeMu (and thus the broadcast loop) forever.
const writeDeadline = 10 * time.Second

// WriteJSON writes one JSON frame, serialized against every other
// writer on this connection. NEVER write to Conn() directly.
func (wsc *WebSocketClient) WriteJSON(v any) error {
	wsc.writeMu.Lock()
	defer wsc.writeMu.Unlock()
	if err := wsc.conn.SetWriteDeadline(time.Now().Add(writeDeadline)); err != nil {
		return err
	}
	return wsc.conn.WriteJSON(v)
}

// WritePing sends a keepalive ping through the same write mutex.
func (wsc *WebSocketClient) WritePing() error {
	wsc.writeMu.Lock()
	defer wsc.writeMu.Unlock()
	if err := wsc.conn.SetWriteDeadline(time.Now().Add(writeDeadline)); err != nil {
		return err
	}
	return wsc.conn.WriteMessage(websocket.PingMessage, nil)
}
```

Two details in there are the whole post.

**The deadline goes inside the lock.** I had the deadline logic before the mutex, and my first refactor almost left it outside:

```go
// WRONG — sets a deadline on a connection someone else may be writing to
c.Conn().SetWriteDeadline(time.Now().Add(writeDeadline))
if err := c.Conn().WriteJSON(message); err != nil { ... }
```

Two problems. First, `SetWriteDeadline` applies to *the next write on the connection*, not to your write specifically. If writer A sets the deadline and writer B wins the race to the socket, A's timeout is now silently guarding B's frame and A's own write has no deadline at all. Second, it keeps the footgun the mutex was installed to defuse: `Conn()` is still public, and "every write goes through the wrapper" is a convention until someone writes a ping from a new goroutine. The rule I landed on: `Conn()` is for reads and close only; every write goes through `WriteJSON`/`WritePing`, and the doc comment on both says *NEVER write to Conn() directly*.

**The dead-client reaping was a second bug wearing the first one's coat.** The old broadcast loop looked like this:

```go
h.mutex.RLock()
for client := range h.clients {
	if !client.ShouldReceive(jobID, hasJob) { continue }
	if err := client.Conn().WriteJSON(message); err != nil {
		delete(h.clients, client)   // ← map write under a READ lock
		_ = client.Close()
	}
}
h.mutex.RUnlock()
```

That `delete` is a map mutation while holding an `RLock`. It's a concurrent-map-write panic waiting to happen — the runtime even says so explicitly if you're lucky — and it was reachable from the *same* broadcast path. It also held the read lock across network writes, so every new-connection registration blocked behind the slowest peer's TCP window.

The rewrite is a snapshot-and-reap shape worth stealing for any hub-like structure:

```go
h.mutex.RLock()
targets := make([]*WebSocketClient, 0, len(h.clients))
for client := range h.clients {
	if client.ShouldReceive(jobID, hasJob) {
		targets = append(targets, client)
	}
}
h.mutex.RUnlock()

var dead []*WebSocketClient
for _, client := range targets {
	if err := client.WriteJSON(message); err != nil {
		dead = append(dead, client)
	}
}
if len(dead) > 0 {
	h.mutex.Lock()
	for _, client := range dead {
		if _, ok := h.clients[client]; ok {
			delete(h.clients, client)
			_ = client.Close()
		}
	}
	h.mutex.Unlock()
}
```

Read lock held only for the map iteration. Writes happen lock-free (per-client `writeMu` does the real work). Reaping happens under the write lock, and the `if _, ok :=` re-check matters: a client can be concurrently unregistered by its read loop between the snapshot and the reap, and deleting a client that a *new* registration replaced would evict the wrong one.

## Make the panic reproducible

An intermittent panic you can't reproduce is a bug with a timer. The regression test drives the exact pair that collided in CI — the hub broadcast loop and the read loop's acks, hammering one connection — and runs it under `-race`:

```go
func TestWebSocketConcurrentWrites(t *testing.T) {
	hub, srv := startWSHub(t)
	c := dialWS(t, srv.URL)
	// ... drainer goroutine reading frames so writes never block ...

	var wg sync.WaitGroup
	for i := 0; i < 4; i++ { // broadcast writers
		wg.Add(1)
		go func() {
			defer wg.Done()
			for k := 0; k < 200; k++ {
				hub.BroadcastJobUpdate(jobA)
				if k%32 == 0 {
					hub.BroadcastAgentEvent("agent_event", map[string]any{"k": k})
				}
			}
		}()
	}
	wg.Add(1)
	go func() { // control-writer: server-side acks ride the read loop
		defer wg.Done()
		for k := 0; k < 150; k++ {
			if err := c.WriteJSON(map[string]string{"op": "subscribe", "job_id": "job-A"}); err != nil {
				return
			}
		}
	}()
	wg.Wait()
	// ... final op must still round-trip: the write path survived ...
}
```

Without `writeMu`, `go test -race` reports a DATA RACE on the connection and the panic eventually lands. With it, green. The test also encodes a lesson I learned the previous week in the same file: a timed-out read *permanently poisons* a gorilla connection (`NextReader` caches the first read error), so the drainer must be fully stopped before any assertion reads, and negative assertions get dedicated connections. Two rules from the same 900-line library, both learned via outage-shaped surprises.

## Takeaways

1. **Read the concurrency contract of every network library you adopt.** "One reader, one writer" is not idiomatic Go — Go APIs usually shrug at concurrency — so it's easy to miss. If the doc doesn't say, assume the socket is a single-threaded object and lock accordingly.
2. **One mutex per connection, held across deadline+write as a unit.** The deadline is part of the write, not setup for it.
3. **Audit what else your lock was protecting.** My `RLock`-with-`delete` was a second race disguised as plumbing. Snapshot under read lock, write outside, reap under write lock.
4. **Turn intermittent panics into deterministic tests before you move on.** A regression test that only *would have* caught the bug is a rumor. Make it `-race`-red without the fix or it's decoration.

Three writers, one mutex, zero panics. The firehose keeps flowing.
