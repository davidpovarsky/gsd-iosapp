# Live archive restoration: proposed current-row transaction

Status: read-only design, 2026-12-04. No restore worktree, source edit or native run has started.
Conversation conv-ffe07ff435bd42b8822960d4fe2aed3c; agent agent-e1f176b10cc642a8a92c90a69a5cdda8; run chat-08791f8b64f94ed8846bca1688908f56.

## Ownership, base and exact scope

The 11:58 UTC Asana/Heartbeat/Git/process audit found QL-11-FLOW 1221095716300678 open, our sealed archive worktree clean at 671606d0e43cdfc407f8961ddba464c3560f70a6, and no separate live-restore claim. The original owner remains active on native UI/Watch/SDK/release; another owner's Hanlin compiler/test is active on Mac2 and is untouched. All our Archive jobs are terminal. Root owns publication. This design does not allocate that Mac or start any process.

Proposed branch, only after root reviews this contract: fix/gsd-live-restore-atomic-20261204, isolated child of 671606d0. Proposed worktree: /mnt/development/projects/worktrees/gsd-live-restore-atomic-ffe07-20261204.

Product files:
- GSDKit/Sources/GSDStore/TaskStore.swift: only restore(_:) and its contract comment.
- GSDKit/Sources/GSDStore/ArchiveRepository.swift: additive restoreArchivedTaskAndEnqueue protocol/default/GRDB implementation; reuse the existing AtomicArchiveMutationError cases. Do not alter the sealed archive implementation or old archive/restore/backup APIs.

Focused new tests/support and evidence only otherwise. One specifically required existing fixture substitution is described below. General save, upsertEnqueued, TaskRepository, queue implementation/schema, serialization, engines, UI/host files, backup/import, Trash restoration, automatic archive selection and retry policy remain unchanged.

## Actual original authority

Shipped single and bulk archive actions call TaskStore.restore in App/Archive/ArchiveListView.swift lines46/82. TaskStore.restore lines1021–1026 copies the caller, reads clock for updatedAt, then calls upsertEnqueued(update,beforeUpsert: archiveRepository.restore).

TaskStore.upsertEnqueued lines882–900 admits its FIFO, checks cancellation, resolves generation through syncQueue.all(), reads the queue clock through enqueue, inserts a queue row and invokes onMutation immediately when enqueue succeeds. It then calls old archiveRepository.restore(id:) and finally repository.upsert(callerCopy). A later failure attempts to remove only this newly queued item. The original restore has no reminder scheduling/cancel call.

ArchiveRepository.restore(id:) lines143–150 independently reads the stored archive, saves that stored task to tasks, and deletes archivedTasks in one transaction. Missing archive is a repository no-op; TaskStore nevertheless then upserts its caller. The caller update and queue therefore are outside the archive move transaction.

Original successful command clock contract: domain updatedAt clock first; queue timestamp clock second, after queued-generation resolution. Noop enqueue counts as success and invokes the callback. Real unbound enqueue failure is swallowed and restoration proceeds without a callback; generation-bound enqueue failure propagates before restoration.

The old explicit archive(_:at:) is the backup authority in restoreCompanionStores lines1352–1359. It and old restore(id:) stay byte-identical. Existing rich-content/sync tests directly call old restore(id:); their API behavior is outside this new live command.

Primary byte authorities are recorded in original-authority.json, including current Store659257df, Archive39571b38, TaskRepository5086c092, SyncQueueRepositoryca599a12, queue item94b11066, recordf08295c0, ArchivedTaskRecord9e9ac9ba and original shipped callers.

## Hypotheses needing actual original RED, not yet proven by execution

1. A stale archive-card caller overwrites a newer stored archive's title, raw rich bytes, children, dependencies, completion/Saved state or time data when the final caller-derived upsert follows restoration.
2. A second stale restore after the first restoration and an acknowledged editor change overwrites that live change although the archive no longer exists.
3. A stale restore after permanent removal, or after a real restore-then-Trash deletion, can recreate the task solely from the caller.
4. A failure of the final freshened-row write leaves the earlier archive move committed, removes the outbox in compensation and has already emitted onMutation. A deterministic SQL trigger can reject freshened INSERT and UPDATE while allowing the original stored-date first INSERT, so it exercises the same intended final-write failure in both versions.
5. An edit acknowledged in the original gap between archive restoration and final caller upsert can be lost. A test-only task-repository forwarder may gate the original final upsert before delegation. Candidate code will have no such separate call; the fixture must record operation-finished instead of pretending that the old gap still exists.

Actual RED will use the unchanged sealed671 source. Preserve every raw failure, fixture-only failure and assertion count separately. If any hypothesis does not reproduce, narrow the claim and implementation accordingly.

## Proposed transaction contract

Add:
```swift
func restoreArchivedTaskAndEnqueue(
    id: String,
    queue: any SyncQueueRepository,
    transform: @Sendable (Task) throws -> Task,
    makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
) async throws -> (task: Task, enqueued: Bool)?
```

The default custom-repository implementation throws unsupportedRepository. GRDB accepts the original GRDBSyncQueueRepository using the identical backing writer, or explicit NoopSyncQueueRepository. A different pool on the same SQLite file is not the same writer for this pair; separate Stores are supported by each pairing its own archive/queue with its own writer. Unknown wrappers fail before writes and have no unsafe sequential fallback. App/GSDApp.swift and all non-test Archive constructor references are original same-writer GRDB; the only other existing Archive conformer is test LoggingArchive. None of those active-owner files need edits.

One original dbWriter.write transaction, with the original busy mode and no new retry:
1. Fetch ArchivedTaskRecord for exact SQLite ID. Missing archive returns nil before transform, queue read, clock, callback or writes. Existing live or Trash data is left untouched.
2. If a live TaskRecord with the same exact ID also exists, fail invalidMutation before clocks or writes. This deliberately strengthens the new live-command conflict boundary: never silently overwrite a simultaneously present live row. Keep both copies for review. Old restore(id:) retains its historical overwrite behavior. This policy requires root agreement and a separately labeled new contract control; it is not presented as an already-established original invariant.
3. Decode the current archived task, call transform once. The Store transform changes only updatedAt with its captured clock. Validate exact ID and that every other domain value/UTF-8 scalar is unchanged. Use Task equality plus a local sorted-key JSONEncoder with default Date representation, as at the sealed archive boundary. Never mutate shared GSDJSON or normalize rich/Unicode bytes.
4. Read and decode ALL original SyncQueueRecord rows in timestamp order, or [] for Noop, preserving the original global syncQueue.all() error boundary. Unlike the live-archive optimization, this scope does not isolate unrelated malformed payloads. Swift-equivalent task-ID grouping and byte-exact generation authority remain in the original resolver.
5. The Store queue factory resolves generation from that complete current snapshot, then reads its second independent clock and calls the existing makeQueueItem with operation update and the transformed task. Validate exact task ID, update operation and byte/value-exact payload. Reject a factory ID that already exists in the real queue before any write; Noop does not inspect an otherwise unused persisted queue. These public factory checks are explicit additive API contracts.
6. Attempt queue serialization/insertion first, just as the original command. On an ordinary statement/encoding failure: generation-bound -> throw; unbound -> continue with enqueued=false. Noop sets enqueued=true without persisted outbox. Do not clear previous deletes or writes: old restore adds update, leaving all prior queue rows available to the original sync engine.
7. Insert the freshened task, rather than upsert, then delete the archived row and require the deletion to succeed. A live-ID collision cannot become an overwrite. Read back the inserted task in the same transaction to return storage-normalized dates. Missing/decode failure aborts the entire write.
8. Return task/enqueued; release Store FIFO and emit onMutation once only if enqueued. No new reminders. No postcommit cancellation check that could hide a successful mutation.

All task/archive/outbox writes are one commit or rollback. Successful local unbound best effort remains explicit. A transaction-aborting queue error such as RAISE(ROLLBACK) cannot be swallowed into writes outside the transaction: the pinned GRDB transaction-aborted guard must make the command fail and leave all state intact. The old separate-write implementation could continue after a separately rolled-back enqueue; this fatal-error distinction must be documented and separately tested, not called universal error parity. No global timeouts or retry expansion.

## Deliberate behavioral boundaries

- Missing archive becomes a live-command no-op, preventing stale reconstruction. It skips generation/clock/errors that the old caller-upsert path could reach.
- Simultaneous active+archived same-ID state is a typed failure in the new command, preserving both; legacy repository restore unchanged.
- Successful two-clock order is retained. Domain clock moves from before FIFO admission to inside the current-row transaction. Invalid capability, missing archive or live collision now consumes no clock; generation/queued-payload failure after transform consumes only the domain clock. Failure timing is stated, not assumed identical.
- Successful callback moves from queue insertion to after the full commit. Failed restoration never announces success. Unbound ordinary queue failure retains no-callback local success.
- Noop retains callback-on-success. Cancellation is checked at FIFO admission and follows actual GRDB cancellation behavior at begin/statements/commit; no promise that every arbitrarily timed cancellation before return rolls back. Postcommit callback cancellation must not suppress already-committed effects.
- Existing SQL identity, raw rich bytes, flags, notification/time/history fields and original date serializers stay authoritative. No new full validator or retention rule is added.
- No universal load/concurrency claim: the preexisting Saved45/46 SQLITE_BUSY failure remains OPEN; no new busy retry for restore.

## Focused original RED and candidate controls

Use actual GRDB databases and original TaskStore calls; no mocked persistence, client retry, timeout increase or accepted suite replay.

Original RED cases:
- Stale archived snapshot restoration, with exact rich bytes and complete current row, across one Store, two Stores/one writer, two separate pools.
- Repeated stale restore after a newer live edit in those three modes; only one restoration mutation/outbox, no reset of newer updatedAt.
- Missing / permanent-delete / actual Trash tombstone scenarios: no resurrection or side effects.
- Original final-upsert gap with an acknowledged current edit, one-writer and separate-pool fixtures. Record either old gate entered or candidate operation finished, and do not relabel that as a load test.
- Freshened-row rejection using paired synthetic INSERT/UPDATE triggers, bound and unbound queue; archive/raw row/timestamp/outbox bytes preserved and no callback.
- Archive-delete rejection after task insert, plus postcommit callback snapshot. Separate data rollback from callback timing failures.

Retained controls:
- Two distinct advancing-clock readings, current updatedAt and queue timestamp; full flags/rich/date bytes preserved except the documented updatedAt change.
- Original bound generation inheritance across pending/failed/delete rows, invalid/conflicting generation, Swift-equivalent imported IDs, unrelated malformed queue payload still rejects.
- Bound queue ABORT rejects; unbound queue ABORT restores locally with no queue/callback; transaction ROLLBACK fails closed in the candidate.
- Noop restoration; normalized readback; no old outbox clearing; other-task and retained-delete bytes; cancellation before admission and cancellation initiated by postcommit callback.
- Candidate-only API tests: custom repository/queue, mismatched writer, wrong mutation fields/bytes/dates, wrong queue payload/operation, occupied queue ID, dual active/archive ID, failed readback.
- Original ArchiveRepositoryTests.restoreMovesRowBackToTasks, TaskStoreArchiveTests.archiveThenRestoreRoundTrips, TaskStoreEnqueueTests.archiveEnqueuesDeleteAndRestoreEnqueuesUpdate, original rich legacy archive restore and backup-stamp checks as needed for exact unchanged APIs.
- Original GSDSyncTests.SyncEngineUndoAfterFailedDeleteTests.archiveRestoreAfterAFailedDeleteKeepsTheTask unchanged: demonstrates the retained failed-delete/update sequence through the actual original engine with its existing synthetic executor.

One original fixture adaptation proposed:
ShareGenerationQueueTests.archiveAndRestoreCarryTheOriginalGeneration currently gets FaultQueue even when no failure is configured (rig116–123). It is already incompatible with sealed671's documented archive same-writer guard and was not in that gate. Construct a local Store for just this test with the existing rig.database/repository/real rig.queue, use it for archive and restore, and preserve seed, all generation assertions and every failure-injection fixture unchanged. No blanket wrapper retrofit.

Final evidence must bind exact base/candidate sources, tests, original commands, host/process preflight, terminal exit/status, raw logs, actual function/case counts, all fixture corrections and affected original controls. Finish and peer-review this scoped result before choosing another lane.
