# Atomic GSD dependency mutations — 2026-12-04

## Outcome

The current-row fix in parent `4066dc80485f1cd35df42d7a8b3d145505ab9a3d` prevented stale caller snapshots from overwriting newer content. A separate race remained between the database read and write. Two successful dependency actions could lose one of their edges, or independently validate and then commit the reciprocal edges A → B and B → A.

This patch performs current-row lookup, original DependencyGraph validation, generation resolution, outbox insertion and row update in one original GRDB SQLite write transaction. No acknowledged dependency edge is lost in the exercised races, and reciprocal additions commit only one edge.

Branch: `fix/gsd-atomic-dependency-20261204`.
Conversation: `conv-ffe07ff435bd42b8822960d4fe2aed3c`.
Worker: `agent-e1f176b10cc642a8a92c90a69a5cdda8`.
Worktree: `/mnt/development/projects/worktrees/gsd-atomic-dependency-ffe07-20261204`.

## Native failure reproduction and focused acceptance

The original GSDKit package and real GRDB repositories/outboxes ran on Mac 2 using Xcode 27.0 (27A266a), Apple Swift 6.4. The existing owned source directory and compatible scratch/cache were reused sequentially. No simulator, UI, signing or release job ran in this lane.

The scheduling adapter takes two actual GRDB snapshots, returns the first, then returns the second only after the first complete action. It changes scheduling only; all reads/writes use the original database. This makes the post-read race reproducible without time-based sleeps, fake task state or a raised timeout.

| Scenario | Original behavior | Corrected behavior |
| --- | --- | --- |
| Disjoint edges, one TaskStore | Two successes, one edge lost | Two successes, both edges retained |
| Disjoint edges, two stores/one writer | Two successes, one edge lost | Two successes, both edges retained |
| Disjoint edges, two pools/one SQLite file | Two successes, one edge lost | Two successes, both edges retained |
| Reciprocal edges, one TaskStore | Two successes, invalid cycle stored | One success, one cycle rejection |
| Reciprocal edges, two stores/one writer | Two successes, invalid cycle stored | One success, one cycle rejection |
| Reciprocal edges, two pools/one SQLite file | Two successes, invalid cycle stored | One success, one cycle rejection |

**RED:** job `job_eacae3e4057d`, actual swift-test exit 1. Two parameterized tests, six cases, 18 assertion issues; all six failed. Every action returned success and all contention-retry counts were zero. These were demonstrated data/graph failures, not database-busy failures. Completed 06:06:52 UTC, elapsed 6.44 s including compilation.

**GREEN:** job `job_3fffc478d498`, actual exit 0. **21 tests in four suites passed** (25 parameter cases in total): the two three-case concurrency tests; ten transaction/queue cases; six prior stale-row regressions; and the three affected existing add/cycle/remove tests. Completed 06:12:27 UTC, elapsed 14.52 s including compilation; test runtime 0.174 s.

The concurrency assertions/input source is byte-identical in RED and GREEN:
`1830652fb713d71d7a340dc512fc7340bf7fc5582cddd45086837b3fc680a659`.
The scheduling adapter gained only a forwarding method for the new atomic repository protocol operation. That forwarding sends the operation to the original GRDB implementation, whose read is inside the write transaction. The original RED adapter is retained as `red-read-barrier-adapter.swift`; its source hash and both phase hashes are recorded.

The 345 previously verified package files were checked again. Only TaskStore.swift, TaskRepository.swift and SyncQueueRepository.swift differ among them. New test sources are individually hashed. Package.swift, Package.resolved, schema and the graph engine are unchanged.

## Implementation and preserved contracts

TaskRepository's new synchronous transform boundary follows the existing `dbWriter.write` pattern used by atomic replace/import and Trash restore. The locked GRDB 7.12.0 source confirms that this write uses an IMMEDIATE transaction, preventing another connection from changing the graph between validation and commit.

TaskStore's dependency methods supply the original graph policy and queue-generation resolver. Its existing mutation FIFO coordinates these operations with its own queued writes/imports. Other stores/connections obtain the same SQLite transaction protection. Removal reads only the current target, avoiding an unnecessary whole-graph fetch.

The outbox is written through the same database writer as the task. One read-only identity helper verifies that an injected GRDB queue uses that exact writer. The existing NoopSyncQueueRepository is explicitly supported. Unknown/custom queue implementations, mismatched writers and repositories without an atomic implementation fail with typed configuration errors; there is no unsafe two-write fallback.

The ten additional native transaction tests verify:

- Pending/failed generation binding is inherited from queue rows read inside the transaction.
- Conflicting generations leave task and outbox unchanged.
- A failed task-row update rolls back the new outbox item.
- A failed bound enqueue leaves the task unchanged.
- An unbound enqueue failure retains the original best-effort local-write behavior and does not emit a successful-enqueue callback.
- Noop queue behavior still updates the row, emits its successful mutation callback, and creates no persistent outbox row.
- A queue with another writer is refused.
- A custom queue is refused rather than silently bypassed.
- A legacy repository must explicitly implement atomic mutation.
- A duplicate edge remains a no-op even if unrelated generation resolution for a new write would fail.

No missing target is recreated. Current-row title, notes, rich content, completion and other dependencies remain protected by the six prior regressions, rerun because the dependency write path changed. No schema, general upsert, clock/HLC format, queue serialization, original graph API, SDK or app UI implementation changed.

## Contention evidence and limits

The original AppDatabase busy policy is unchanged: GRDB's default is `immediateError`. In GREEN, each separate-pool scenario recorded one actual SQLITE_BUSY result (raw code 5). The explicit test client retried that failed operation after 5 ms and then re-read/revalidated the entire transaction. The other four scenarios had no contention retries.

These retry counts and raw codes are printed in the original log. They establish preservation of every acknowledged write and safe cycle rejection after client retry. **They do not establish automatic retry in the application UI.** Production dependency methods currently surface a busy error; an automatic dependency-only retry would be a separate, narrowly scoped change. No global timeout/configuration was changed.

These are actual native database/store concurrency checks, not proof of two/three/four OS windows, device interaction, cloud-load behavior, or arbitrary direct repository updates outside these dependency operations. Native UI/TestFlight gates remain with their existing owner.

## Evidence and reproduction

The JSON receipts retain each exact command, native exit code, source hashes, timestamps, disk observations and original log hash. Logs are preserved losslessly as gzip with original/compressed hashes in `evidence-integrity.json`. The successful Sentinel wrapper recorded the expected RED failure; wrapper success is not a passing test result.

For the original reproduction, use parent 4066dc80 with the unchanged TaskStoreAtomicDependencyTests.swift and the retained RED adapter copied into GSDStoreTests. Run only `TaskStoreAtomicDependencyTests` with the original package/lock. The corrected exact command is in `atomic-green-result.json`.

The earlier graph performance/18-test evidence and current-row/9-test evidence remain separate, tied to their own source commits. Long accepted soaks and unrelated native UI suites were not replayed.
