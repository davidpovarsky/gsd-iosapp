# GSD dependency mutation snapshots — 2026-12-04

## Confirmed defect and correction

Dependency actions accepted a Task value from the caller. Adding an edge read the current graph for validation but then wrote the caller's older task. Removing an edge also wrote that older value. A window or asynchronously lagging UI could therefore erase a more recent title, notes, rich document, completion or dependency edit. Actions arriving after deletion could recreate the task and queue that recreated row. Repeated actions could also enqueue and restamp an edge which was already in the requested state.

The two existing TaskStore methods now operate on the current stored row. Addition takes that row from the same fetched snapshot used for graph validation. Removal fetches it by ID. Missing rows and already applied changes are no-ops. Existing graph validation and persistence/outbox APIs remain in use.

Base: `4072c79545e10243db04954ae898a594b33b300c`.
Branch: `fix/gsd-dependency-current-row-20261204`.
Conversation: `conv-ffe07ff435bd42b8822960d4fe2aed3c`.
Worker: `agent-e1f176b10cc642a8a92c90a69a5cdda8`.
Worktree: `/mnt/development/projects/worktrees/gsd-dependency-current-row-ffe07-20261204`.

Production scope is only `TaskStore.addDependency` and `TaskStore.removeDependency`. The original queue, reminders, sync, rich editor, repository APIs and package/lockfiles were not modified.

## Actual native RED → GREEN

The six new regression tests use the original TaskStore, actual in-memory GRDBTaskRepository and GRDBSyncQueueRepository. No repository or queue test double is used.

| Phase | Actual command exit | Result | Elapsed |
| --- | --- | --- | --- |
| Original Store, six new cases | 1 | All six failed, 18 recorded assertion issues | 5.88 s |
| Corrected Store, six new plus three affected existing cases | 0 | Nine tests passed in two suites | 7.35 s |

The original failing log is retained. It shows title/notes/richContent/completion/dependency loss, unexpected queued writes, and deleted-task resurrection. The corrected run verifies the persisted row and exact queued payload; repeated and deleted-row actions leave no new queue item. The original successful-add, cycle-rejection and edge-removal tests also pass.

Native environment: Mac 2 `b9c3396a-d75c-4700-870e-9cb7387c97ae`, Xcode 27.0 (27A266a), Apple Swift 6.4, original GSDKit package. Existing isolated directory and compatible cache were reused sequentially at `/Users/m1/builds/gsd-dependency-ffe07f-20261204`. Preflight verified all 345 previously transferred package files unchanged, no compiler job active, and 55,586,976 KiB free.

Only the six-test source was added for RED. The GREEN transfer then changed only TaskStore.swift among those 345 files. Both phases verified the unchanged test source SHA-256, and the original Package.swift and GRDB lock stayed unchanged.

RED job: `job_6802b7bac005`, closed 2026-12-04 05:47:07 UTC.
GREEN job: `job_fb90deaa78c5`, closed 2026-12-04 05:48:42 UTC.

Original Store SHA-256: `3b42174c92acacb497346541127480f563befc9d1807cfdb7e19b1cf151a8e29`.
Corrected Store SHA-256: `5e5a86e6fb62338df79ae4968fc1c30156cbdf9c79c0a1c270e2ea16b53a560e`.
Identical RED/GREEN regression test SHA-256: `1419fb10804ede3da4623836a35ef0b7860f182cec1ce69e6ffff8a9a009b808`.

`stale-*-result.json` contains each exact command, source/test hashes, actual test exit, timestamps and original log hash. The raw logs are preserved losslessly as gzip; `evidence-integrity.json` verifies original and compressed bytes. The Sentinel wrapper successfully recorded the expected RED failure; its own exit 0 is not a passing test result.

## Semantics and remaining boundary

A live target still uses the original graph's self-reference, missing-dependency and cycle checks. A target already deleted before the action is now a no-op, consistent with the existing store's ID-based focus and editor-save behavior. A no-op does not stamp the task or add an outbox row.

This patch fixes stale caller values and deletion already visible at the action's database read. TaskStore is a MainActor class, but its existing queue FIFO starts inside upsertEnqueued after asynchronous reads. The patch does not make a read/validate/write sequence atomic against a mutation interleaving after that read, or against a second store/process. That broader transaction boundary would require a separately owned repository/queue change. No actual 2/3/4-window UI acceptance, simultaneous cross-process graph transaction, simulator or TestFlight credit is claimed.

The previously accepted long soaks and app UI suites were not repeated. The earlier 18-test graph suite and algorithm measurements remain separately recorded in dependency-queue-20261204.
