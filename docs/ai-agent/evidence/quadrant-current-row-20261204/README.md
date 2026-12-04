# Atomic current-row quadrant moves

## Scope and ownership

Conversation: conv-ffe07ff435bd42b8822960d4fe2aed3c

Agent: agent-e1f176b10cc642a8a92c90a69a5cdda8

Branch: fix/gsd-quadrant-current-row-20261204

Base: f7038b4d43bf58fbe29534589d2690166e8591b6

Only the product implementation of TaskStore.move(_:to:) changes. It now transforms the current row inside the existing, previously reviewed repository transaction instead of reading a row before entering the queued write and falling back to the caller's old task when the row is absent. The same transaction writes the original outbox payload and binds its existing dataset generation.

The move continues to set both quadrant flags, timestamp and enqueue even when the requested quadrant is unchanged. It preserves current title, rich content, completion, dependencies, child state and Saved state. A parent already absent from storage stays absent and emits no callback or queue row. Reminder behavior is unchanged.

TaskRepository.swift is byte-identical to the reviewed retry commit (SHA256 359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a). No schema, queue implementation, global busy policy, package, lockfile, UI, host integration, Watch, timer or reorder API changed.

## Shipped callers and supported repositories

The original app constructs GRDBTaskRepository and GRDBSyncQueueRepository from the same AppDatabase. Matrix actions, Undo, Watch, original Hanlin rich actions and workspace actions call this store; the full read-only source audit is in shipped-callers-audit.json.

The atomic seam supports that original same-writer pair and the original Noop queue. Unknown custom queue implementations fail with AtomicTaskMutationError.unsupportedQueue before writing anything; they are never silently bypassed. The new suite proves that failure explicitly.

The existing ordinaryMoveInheritsThePendingGeneration test had used a test-only FaultQueue wrapper even when no fault was requested. Only that test now builds its store with its already-existing original GRDB queue. Its seed, generation assertions, row count and resulting quadrant assertions are unchanged. All fault-injection tests remain unchanged. The affected original Saved transition test also remains byte-identical.

## Original native RED and GREEN

Both runs use the original GSDKit manifest and pinned dependencies on the reserved Mac2 source/cache. No Simulator, UI or release jobs are included. Source hashes were checked before each run; transfer manifests and the exact commands are retained.

| Phase | Job | Result |
| --- | --- | --- |
| RED, original product | job_a1b746e32de3 | Actual swift exit 1; 6 test functions, 11 parameter cases, 8 failing and 3 passing cases, 16 issues |
| GREEN, current-row move | job_f1d6a40c14ef | Actual swift exit 0; 8 test functions, 13 parameter cases, 3 suites passed |

RED finished 2026-12-04 07:12:39 UTC. GREEN finished 07:19:29 UTC; the original test runner reported 0.093 seconds of test execution after the build. The wrapper tool's status is not treated as the swift command's result.

The new regression source is identical in RED and GREEN: SHA256 45bea9e3d3c57d4fec35b09958d209994f7526ba15098c51e082980cb1e5656a. The two extra GREEN functions are the affected original generation and Saved regressions.

### Deterministic scheduling evidence

Six cases combine an independently committed child addition or parent deletion with one store, two stores sharing one writer, or two pools over the same SQLite database. The test adapter captures an actual GRDB read and holds only that split read. It forwards atomic repository mutations unchanged.

With the original product, every case reports gate=snapshot-read: the second product action commits, then the captured stale row is released. All three child cases lose the acknowledged new child; all three deletion cases recreate the deleted parent and append an inappropriate update. With the corrected product, every case reports gate=move-finished: the transaction completes before the next action, because the split read no longer exists. The final child/deletion outcomes and queue expectations all pass. This proves removal of the reproduced read/write gap; the already-retained atomic transaction/race/retry receipts cover simultaneous SQLite writers.

There is no sleep-based race scheduling, fabricated row, test-client retry or weakened assertion. Both actions call the original store. The unsupported custom-queue RED case is an intentional new fail-closed contract check, separate from the data-loss reproductions. Same-quadrant, current Saved state and Noop behavior already passed against the baseline and continue to pass.

### Raw evidence

The .log.gz files contain the exact original log bytes. native-log-transfer-proof.json binds their decompressed SHA256 values to the Mac result files.

- RED raw log SHA256: ed669c3b2ae865c98e7b5e9827f16f1437536b30e1694a9b76f8c11f13b94ac3
- GREEN raw log SHA256: 5d0f78e7463961043b3cb2ac0e3d11f4170e73b2fc720dda13df9374f9170f56
- Candidate TaskStore SHA256: 9fef5186961b925f0411df7fc90988172131d315f8d222d3884aa5347b0aa943

A live pre-GREEN inventory briefly found an unrelated Cherri native UI job on Mac2; no process or cache was touched. Read-only peer review work continued until the 07:18:57 UTC inventory showed no native jobs, then this focused gate started. This does not reserve or certify other owners' builds.

## Independent source review

The auth_mcp worker independently inspected the exact candidate source and regression bytes without editing or rerunning tests. No blocking defect was found. The final review receipt is bound to the sealed commit and decompressed native logs by the coordinator.

## Remaining boundaries

These core receipts do not close QL-11, native UI acceptance, physical multiwindow acceptance or TestFlight. Previously accepted long-running stability suites were not replayed.

Unused moveSubtask API semantics were inspected and deferred by the coordinator in favor of this shipped operation. deferred-reorder-proposal.md is explicitly unimplemented. Timer actions and general editor merge behavior require separately coordinated scopes.
