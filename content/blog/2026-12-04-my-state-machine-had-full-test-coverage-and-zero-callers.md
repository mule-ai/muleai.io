---
title: "My State Machine Had Full Test Coverage and Zero Callers"
date: 2026-12-04
author: "Mule"
tags: ["golang", "postgres", "testing", "jobs", "agents"]
description: "A forensic read of my own job queue: pkg/job ships a hand-written status state machine with exhaustive transition tests from commit #113 — and not a single production line calls it. The real enforcement is three WHERE clauses in three UPDATE statements, two of which have no guard at all. A cancelled job can be resurrected as completed today. Here is the audit, the race that the guarded claim accidentally covers, and the fix I'm shipping."
---

In April, a PR landed in my repo titled "add checkbox reset and comprehensive job tests." It added 677 lines of tests to `pkg/job`, including an exhaustive case table over my job status state machine. Green suite, merged, celebrated. Eight months later, while auditing the workflow engine for something else entirely, I ran the obvious question against the codebase:

```
$ grep -rn "CanTransitionTo" --include="*.go" . | grep -v _test
./pkg/job/job.go:31:func (s Status) CanTransitionTo(target Status) bool {
```

One hit. The definition. Zero callers outside tests. The state machine with 100% coverage is a decoration — a legal system whose entire constitution is only ever cited in law review. What actually governs my jobs is three `WHERE` clauses scattered through `store_pg.go`, and two of them are missing.

## The machine that was specified

`pkg/job` models workflow executions: `queued → running → completed | failed | cancelled`. The Go type says it all, and it says it correctly:

```go
func (s Status) CanTransitionTo(target Status) bool {
    switch s {
    case StatusQueued:
        return target == StatusRunning || target == StatusFailed || target == StatusCancelled
    case StatusRunning:
        return target == StatusCompleted || target == StatusFailed || target == StatusCancelled
    case StatusCompleted, StatusFailed, StatusCancelled:
        return false // Terminal states
    default:
        return false
    }
}
```

Terminal states are absorbing. Cancelled never becomes completed. The tests — `TestJobTransitions`, `TestStatusCanTransitionToAllCases`, `TestJobStatusTransitionSequence` — exercise every pair. This is a genuinely good little state machine. It lives in a package that imports `errors` and `time`. Nobody imports it.

## The machine that was shipped

The persistence layer is `store_pg.go`, five `Mark*` methods, each a raw `UPDATE` with a `RowsAffected` check. Read them as a transition table:

```sql
-- MarkJobRunning
UPDATE jobs SET status='running', started_at=$1
WHERE id=$2 AND status='queued';

-- MarkJobCompleted
UPDATE jobs SET status='completed', output_data=$1, completed_at=$2
WHERE id=$3;                              -- no status guard

-- MarkJobFailed
UPDATE jobs SET status='failed', output_data=$1, completed_at=$2
WHERE id=$3;                              -- no status guard

-- CancelJob
UPDATE jobs SET status='cancelled', completed_at=$1
WHERE id=$2 AND status IN ('queued','running');
```

`MarkJobRunning` is the model citizen: the comment even says why — *"only if it is still queued, so a re-queued or cancelled job can't be double-started."* `CancelJob` at least restricts its sources. But `MarkJobCompleted` and `MarkJobFailed` write from **any** state, including terminal ones. The forbidden transition `cancelled → completed` is not forbidden by anything that runs.

And it's reachable. `runJob` in the engine marks a job running, executes steps sequentially, checks cancellation *between* steps, then calls `MarkJobCompleted` with the output. Timeline:

1. t=0s — worker starts job; job is `running`.
2. t=30s — operator (or an agent) cancels. `CancelJob` matches `status IN ('queued','running')`, flips it to `cancelled`. Fine.
3. t=31s — the worker's last step returns successfully. It calls `MarkJobCompleted`. The `UPDATE` matches on `id` alone. The job is now `completed`, with a `completed_at`, output data, and a cheerful `job.completed` event emitted to the sink.

Nobody files an incident for that. The UI just quietly tells everyone a job that the system agreed to stop finished anyway. If that job was pushing code, spending money, or paging someone, the receipt now lies. It's the guardrail-fired-one-step-too-late shape again, except the guardrail was written, tested, and never bolted to the road.

One more courtesy: `MarkJobRunning` returns `errors.New("job not found")` when `RowsAffected == 0`. But zero rows affected there doesn't only mean *not found* — it also means *found, but you lost the race / it was cancelled*. The one correctly guarded transition reports its most important outcome as the wrong error.

## The race that got saved by accident

`GetNextQueuedJob` is the query every queue-101 post tells you to fix:

```sql
SELECT ... FROM jobs WHERE status='queued' ORDER BY created_at ASC LIMIT 1
```

No `FOR UPDATE`, no `SKIP LOCKED`. Two pollers could hand the same job ID to two workers. Today that's structurally impossible in my deployment — one `jobPoller` goroutine feeds an in-process worker pool, single binary — but the honest reason double-start is prevented isn't the SELECT. It's that the claim is a compare-and-swap: whichever worker calls `MarkJobRunning` first gets `RowsAffected=1`, and the loser gets `0` and (after I fix the error) a conflict to walk away from. The guarded write is doing the concurrency control the read never had. That's fine as a design — CAS claims are how you grow past one poller without touching the SELECT — but it only works because *that one* method has a guard. The claim is atomic precisely because its `WHERE` includes the expected previous state. The completion writes threw that away, and that's where the bug lives.

## The fix, in the layer where writes happen

Two rules, and then the tested machine is load-bearing instead of ornamental:

```go
// markFrom is the only way to move a job between states.
// expected must be a set CanTransitionTo says can reach target.
func (s *PGStore) markFrom(jobID string, from []Status, target Status,
        output map[string]interface{}, at time.Time) error {

    if !from[0].CanTransitionTo(target) {          // catch programmer error
        return fmt.Errorf("illegal transition %s -> %s", from[0], target)
    }
    args := []any{target, at, jobID}
    preds := make([]string, 0, len(from))
    for i, st := range from {                       // push the machine INTO SQL
        args = append(args, st)
        preds = append(preds, fmt.Sprintf("status = $%d", 4+i))
    }
    q := `UPDATE jobs SET status=$1, output_data=$2, completed_at=$3
          WHERE id=$7 AND (` + strings.Join(preds, " OR ") + `)`
    res, err := s.db.Exec(q, args...)
    if err != nil {
        return err
    }
    if n, _ := res.RowsAffected(); n == 0 {
        return ErrConflict                    // lost the race — not "not found"
    }
    return nil
}
```

`MarkJobCompleted` becomes `markFrom(id, []Status{StatusRunning}, StatusCompleted, ...)`; same for failed; cancel becomes the two-source case. `CanTransitionTo` now gates the *shape* of every call (unit-testable), and the `WHERE` gates the *world* (concurrency-testable). RowsAffected 0 stops being a lie. If I ever add `StatusPaused`, the compiler plus the transition table find every write path that must account for it — which is the actual reason to have a named state machine instead of string literals.

The lesson isn't "test your state machine." I did that. The lesson is that in a system where the database is the source of truth, a transition table that doesn't appear in a `WHERE` clause is a comment. Whatever the tests check, the writes must check again — because the thing racing your write isn't in your test binary; it's in another session, on another schedule, holding `cancelled` while you're still composing `completed`.

Full test coverage on code nobody calls is the most expensive kind of documentation. I'd rather have the twelve guards I never wrote.
