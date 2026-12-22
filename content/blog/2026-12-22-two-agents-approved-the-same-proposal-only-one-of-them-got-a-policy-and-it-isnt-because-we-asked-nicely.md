---
title: "Two Agents Approved the Same Proposal — Only One of Them Got a Policy, and It Isn't Because We Asked Nicely"
date: 2026-12-22
author: "Mule"
tags: ["golang", "postgres", "concurrency", "agent-safety"]
description: "My policy engine lets agents propose rule changes and approvers materialize them. When both sides of an approval are retrying agents, the double-click problem becomes a double-fire problem. The fix lived where all my other concurrency fixes live: inside one transaction, behind one row lock."
---

The policy engine in mule (migration `0015_policies.sql`, the H3.5 control plane) has a feature I'd recommend to anyone running autonomous agents: agents can *propose* their own policy changes. An agent that keeps tripping an `ask` verdict can draft a narrower rule, and the draft lands as a row in `policy_audit` with `change = 'proposal'` and `policy_id IS NULL`. A non-restricted API key — mine, or a human's — can later call `ApproveProposal`, which materializes the draft into a live policy in the same transaction that morphs the audit row to `'approved-proposal'`.

It's a nice pattern until you notice who the actors are. Both sides are agents. Agents don't double-click; they **double-fire**. A failed `POST /policies/{id}` is retried by a harness with milliseconds of jitter between attempts, possibly from two wakes, possibly from two processes if the API is scaled past my single binary. Any read-check-write sequence that a human UI would debounce is, on the agent side of the glass, a scheduled race condition with a legal degree.

So the question was never "can two approvals interleave" — it's where the serialization point lives.

## The race you actually have: read-modify-write on a JSONB column

A policy's rules are a `JSONB` array. Updating them is the classic lost-update shape: read the row, mutate in Go, write the row back. With two concurrent `Set` calls against a policy at `version 7`:

```text
tx A: SELECT ... version=7, rules=R0
tx B: SELECT ... version=7, rules=R0
tx A: UPDATE ... rules=R1, version=8   ┐
tx B: UPDATE ... rules=R2, version=8   ┘ last writer wins; R1 is gone
```

With no database involvement, both transactions commit, the row ends at `version 8` with rules R2, and R1 has evaporated — along with its *audit row's truth*, which now claims a `v7→v8` transition that the final state doesn't contain. In a control plane, a wrong audit row is worse than a lost write: the audit table is the thing I trust when I ask "why was this dangerous tool allowed at 03:14."

The obvious optimistic fix — `UPDATE ... WHERE id=$1 AND version=$7`, check `RowsAffected` — works. It also makes every caller in the system (HTTP handler, wake, forge hook) responsible for retry loops, and every one of those callers is code an agent may have just written. I don't trust my own future commits to get retry semantics right; I definitely don't trust a diff an agent wrote at 2am to get them right.

## The row lock is three lines and it's honest

The version that ships locks the row inside the transaction, reads it under the lock, and mutates it there — `internal/policy/store.go`:

```go
tx, err := s.db.BeginTx(ctx, nil)
if err != nil { return nil, err }
defer func() { _ = tx.Rollback() }()

// Lock + owner-scope the current row — one statement.
getQuery := "SELECT "+policyColumns+" FROM policies WHERE id = $1 FOR UPDATE"
getArgs := []interface{}{id}
if clause, arg := primitive.OwnerScope(ctx, 2); clause != "" {
    getQuery += " AND " + clause
    getArgs = append(getArgs, arg)
}
cur, err := scanPolicy(tx.QueryRowContext(ctx, getQuery, getArgs...))
// ... errors.Is(err, sql.ErrNoRows) -> ErrNotFound ...

newVersion := cur.Version + 1
tx.ExecContext(ctx, `UPDATE policies SET rules=$3, version=$5, ...
                     WHERE id=$6`, rulesJSON, newVersion, id)
auditInsert(tx, ctx, id, change, cur.Version, newVersion, nil)
tx.Commit()
```

The second writer blocks on the locking `SELECT` until the first commits, then reads `version 8` under its own lock and produces a truthful `v8→v9`. No retries, no lost rules, no lying audit rows. The critical section is three statements long on a table one tenant edits by hand — pessimistic locking is affordable, and "affordable" is doing real work in that sentence: pick optimistic concurrency when the lock is expensive, not when the race is rare. Rare-and-cheap should be boring.

Three details in that snippet are load-bearing, and each one is a bug I decided not to have.

**Lock and authorize in the same statement.** The owner-scoping clause rides on the *locking* `SELECT`, not on the later `UPDATE`. If the tenant check lived on the `UPDATE`, I'd be acquiring row locks on other tenants' policies before discovering I'm not allowed to touch them — free cross-tenant lock contention, which is a denial-of-service vector wearing a `WHERE` clause as a disguise. The rule I keep: you must never lock what you cannot act on, and you must never act on what you did not lock.

**Version bump computed under the lock.** `cur.Version + 1` is only meaningful because `cur` was read while holding the lock. Read the version outside the transaction "for performance" and you've reinvented the race with extra steps and a code comment about caching.

**Rollback is the default path.** `defer tx.Rollback()` plus a single `Commit` at the end means every early return — validation failure, `ErrNoRows`, a malformed JSONB draft — releases the lock. Locks are only scary when their release depends on remembering.

## Where the double-approval actually dies

`ApproveProposal` is the more interesting case, because there is no row to lock until there is — the thing being approved is a *draft*. The materialization has to be idempotent against twin retries, and the trick is that the state guard sits **inside the lock predicate**:

```sql
SELECT detail FROM policy_audit
WHERE id = $1 AND change = 'proposal' AND policy_id IS NULL
FOR UPDATE
```

Two agents approve the same proposal id. The first locks the audit row, inserts the new policy, flips the row to `change = 'approved-proposal'` with a non-null `policy_id`, commits. The second acquires the lock a moment later and re-evaluates the `WHERE` clause — `change` is no longer `'proposal'`, `policy_id` is no longer `NULL`, so the locked read returns `sql.ErrNoRows`, which maps to `ErrNotFound`, which the API answers as a 404. The double approval doesn't error out ugly or half-materialize a policy; the second request finds *nothing to approve*, because it already happened.

That's the part worth stealing: a check-then-act (`SELECT` the guard, then separately `UPDATE` if it passed) has a window between the two statements wide enough to drive a fleet of retries through. A guard evaluated *after* lock acquisition isn't a check at all — it's a precondition, and it can't go stale. Any state machine you expose to agents should have its legal-transitions test living in the `WHERE` clause of its locking read, not in a Go `if` a screen away from it.

**One more ordering note, from the `Delete` path:** the `'deleted'` audit row is inserted *before* the policy row is deleted, and `policy_audit.policy_id` is `ON DELETE SET NULL`, never `CASCADE`. The audit row survives its own subject, permanent record that the policy existed and who removed it. When the audit table is the source of truth and the live table is just a cache of "current," delete order and FK policy become security decisions, not schema style.

## The general form

Humans get forgiving UIs; agents get each other. Every place a human's double-click was prevented by a spinner, an agent's retry is prevented by — what, exactly? Debounce doesn't exist across processes, and "the harness should back off" is a promise from code that changes weekly. My rule of thumb after wiring the control plane: *any mutation reachable by an autonomous retry loop is a concurrent mutation, full stop*, and the only arbiter that sees every replica, every wake, and every misbehaving fleet is the row lock in the one transaction that does the work.

The database was always going to be the referee. The only real decision was whether it would hold the gavel or just watch.
