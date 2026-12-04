# Atomic live archive restoration

Base: 671606d0e43cdfc407f8961ddba464c3560f70a6.
Branch: fix/gsd-live-restore-atomic-20261204.
Conversation: conv-ffe07ff435bd42b8822960d4fe2aed3c.
Agent: agent-e1f176b10cc642a8a92c90a69a5cdda8.
Run: chat-08791f8b64f94ed8846bca1688908f56.

## Result and reproduced defect

TaskStore.restore now restores the current persisted archived task and records its update in one original GRDB transaction. The caller provides identity, not an authoritative replacement snapshot. The only domain-field change is updatedAt. A missing archive cannot recreate a task from a stale card, and an existing live row is never overwritten by this new command.

The original shipped swipe and bulk actions are App/Archive/ArchiveListView.swift lines46/82. Previously TaskStore first queued the caller copy, then ArchiveRepository independently moved the stored archive, then TaskRepository upserted the caller copy. These separate commits let stale snapshots overwrite newer archived content or an edit acknowledged between the two task writes. A final task-write failure could leave the earlier archive move committed.

The unchanged original source was tested before the product edit. It produced 18 failed cases and 12 passing controls, with 39 assertion issues. The disjoint primary failure groups are:

| Group | Cases | Actual original observation |
| --- | ---: | --- |
| Stale archive card | 3 | Newer stored task and rich-content bytes were replaced by the stale caller; its queued payload was stale too. |
| Repeated restore after acknowledged edit | 3 | A second stale restore overwrote the already-restored task's newer live edit. |
| Permanent deletion or real Trash deletion | 2 | A stale restore recreated a task whose archive had been removed. |
| Acknowledged edit between old writes | 2 | Both one-writer and separate-pool cases lost the accepted edit after the held final upsert resumed. |
| Freshened-row failure | 2 | The old stored-date restore had already committed when its later freshened-row write failed. |
| Failed move/callback ordering | 5 | Two archive-delete failures still emitted callbacks; two callbacks observed pre-restoration state; callback-triggered cancellation interrupted the remaining old move. |
| Explicit new no-op policy | 1 | A fabricated caller that had never existed in the archive was accepted by the old caller-upsert path. |

The first five rows are 12 data-preservation cases. The next row is five effect-order cases. Data cases can also fail effect assertions; they are not counted twice. The final case is explicitly new policy, not mislabeled as evidence of losing a previously stored archive.

## Product change

Only TaskStore.restore and an additive ArchiveRepository protocol/default/GRDB method change. The exact reverse-edit proof verifies that the sealed live-archive implementation, legacy restore(id:), explicit archive(_:at:), convenience archive, general upsert/save, queue implementation, serializer and all unrelated production bytes remain unchanged.

The additive method is restoreArchivedTaskAndEnqueue(id:queue:transform:makeQueueItem:), returning an optional storage-normalized task and enqueue-success flag. The Store retains its existing FIFO and checks cancellation at admission.

Within one original dbWriter.write:

1. Read the current archive by exact SQLite ID. Return nil if absent. Refuse a simultaneous live row while preserving both copies.
2. Transform only updatedAt using the injected domain clock. Task equality plus a local deterministic encoder reject other field, Unicode-byte or Date changes. Shared GSDJSON is not modified.
3. Read and decode the original complete queued snapshot in timestamp order. The original generation resolver keeps Swift-equivalent task-ID grouping and byte-exact generation authority.
4. Read the separate queue clock and construct the original update item. Require exact task/payload bytes and a fresh queue ID for a real queue.
5. Attempt the queue write, insert the freshened task, delete the archived row and require deletion success. Read the inserted task back before committing.
6. Release the Store FIFO and call onMutation only after commit, and only when enqueue succeeded. Restoration adds no reminder call.

All previous queue rows, including failed deletes, remain. The unchanged original SyncEngine failed-delete restoration scenario passed with this retained ordering.

## Queue, error and cancellation boundaries

Supported persistence is the original GRDB archive and queue on the same backing writer, or the explicit Noop queue. Each Store may own its own pool on a shared database file, provided its archive/queue pair shares that writer. Passing a different pool as the same operation's queue fails clearly. Unknown custom queue/repository implementations must implement the complete contract; no sequential fallback is invented.

Shipped App/GSDApp.swift and all non-test Archive constructor references use the original GRDB repository. No active native-owner adapter was modified. The existing custom Archive conformer is a test logger; the new API default refuses it.

Restoration intentionally keeps the old global queue decoding boundary. An unrelated malformed queued payload can still reject this operation. This differs from the separately approved live-archive error-isolation change and is not presented as a shared optimization.

An ordinary unbound queue statement failure remains best effort: the task is restored locally with no newly queued item and no callback. A bound failure aborts the entire operation. Noop still counts as enqueue success and publishes once.

A whole-transaction SQLite ROLLBACK is different from statement ABORT. The actual candidate gate proved that after an unbound rollback is caught, pinned GRDB rejects the subsequent INSERT with SQLite error4, “Transaction was aborted,” and leaves all task/archive/outbox rows unchanged. The bound case retains original queue error19 and also rolls back. The old independent-transaction enqueue could continue after its own rollback; this fatal-error distinction is explicit.

The successful command still reads two independent clocks, domain first and queue second after generation resolution. The domain read now occurs inside the transaction, instead of before FIFO admission. Missing archive, active-ID conflict, unsupported capability or admission cancellation does not consume a clock. A malformed queued payload or generation error after transform consumes only the domain clock.

Cancellation follows the actual original GRDB admission/statement/commit behavior. There is no claim that every arbitrary cancellation instant before return forces rollback, and no postcommit cancellation check suppresses an already-committed result. The callback-cancels-current-task control passed.

The original writer busy mode is unchanged. This operation adds no retry or larger deadline.

## Exact native verification

| Phase | Functions | Cases | Result | Finished UTC |
| --- | ---: | ---: | --- | --- |
| Original source RED | 14 | 30 | 18 failed, 12 passed; 39 issues | 2026-12-04 12:18:55 |
| Candidate GREEN | 35 | 68 | All passed; zero issues | 2026-12-04 12:26:55 |

The candidate comprises the same 30 baseline cases, 31 additive API/rollback controls and seven affected original controls. Swift Testing reported 34 functions in GSDStoreTests and one separately selected original GSDSyncTests function. There was no fixture compile failure, test-client retry, failed assertion replacement, scheduling change or second candidate run.

The old-gap fixture gates only the original separate final repository upsert. Both original modes entered that gap and lost the acknowledged edit. Both candidate modes reported operation-finished because there is no such external upsert; the subsequent edit remains preserved. This is a deterministic transaction-boundary regression, not a general load test.

Additional controls cover byte/value-exact transform and payload restrictions, occupied queue IDs, missing/conflicting records, Noop, unknown/mismatched repositories, normalization readback, malformed readback rollback, an ignored archive deletion, actual RAISE(ROLLBACK), retained queue rows and pre/postcommit cancellation.

Seven existing controls selected:

- ArchiveRepositoryTests.restoreMovesRowBackToTasks.
- TaskStoreArchiveTests.archiveThenRestoreRoundTrips.
- TaskStoreEnqueueTests.archiveEnqueuesDeleteAndRestoreEnqueuesUpdate.
- ShareGenerationQueueTests.archiveAndRestoreCarryTheOriginalGeneration.
- RichContentPersistenceTests.trashRestoreAndArchiveRestorePreserveContent.
- CrossPlatformBackupTests.theArchivedRowKeepsItsOriginalArchivedAt.
- SyncEngineUndoAfterFailedDeleteTests.archiveRestoreAfterAFailedDeleteKeepsTheTask.

Only the ShareGeneration test body needed adaptation: its rig always wrapped the actual queue in FaultQueue, even without failure injection. That wrapper was already unsupported by the sealed live-archive API and this test had not been in Archive's 70-case gate. The one body now constructs a Store with the same existing database/repository/real queue for archive and restore. All assertions, seed data and every failure-injection test remain unchanged. The original body, exact proposed diff and applied proof are retained.

The final all-tracked-text call-site audit covers executable sources and probes, including unqualified restore calls. It found exactly four original test methods that call TaskStore.restore; all four are in the 68-case gate above. No additional unsupported wrapper caller was found. The two shipped App calls remain the native owner's UI acceptance scope. TrashListView and UndoTaskToast use separate Trash/Saved/quadrant methods. Direct ArchiveRepository.restore(id:) callers remain a distinct unchanged API.

The private Mac2 workspace used original Xcode27.0 (27A266a), Apple Swift6.4 (swiftlang6.4.0.34.1), the existing pinned package/lock and original GRDB. Each invocation verified its source manifest before running. RED binds161 source/test/package files; GREEN binds166. The original30 test bytes were identical. The final GSDStoreTests and GSDSyncTests binaries were hashed after the gate, with no intervening build in this private workspace. Exact executable copies were then retained under restore-green1-artifacts, with readback SHA256 verification, so a later build cannot replace this evidence. They are raw execution artifacts, not a standalone redistributable test package.

Raw log SHA256:

- RED: 6b17b601c3b698f51cb3a7dff4782601583c3a05b577594aba30c8df241666e0.
- GREEN: 4b8810e73bcb3d487999821ad2bd0c80293ecf79e94cd47c7bd7e752515272f1.

The gzip files decompress to those exact bytes. Phase start/result receipts retain the original commands, clocks, exit codes and source hashes. Product edit proof and native-source-binding tie them to this scoped change.

## Scope still open

This is focused original-package acceptance, not the full native/UI suite or a TestFlight distribution. The earlier Saved45/46 SQLITE_BUSY failure remains preserved and OPEN beside its separate diagnostic/traced results. No broad contention gate is closed here.

Automatic archive eligibility is still selected before its current-row archive command; a possible eligibility race is a separate read-only follow-up. Manual archive and original eligibility/retention rules were not broadened. Cross-store asynchronous reminder ordering, general save paths, Apple device acceptance and distribution remain separate work.

All own native jobs were terminal before the slot was released to the coordinator for a different isolated original test lane. Foreign jobs and worktrees were untouched. Raw operational ownership inventories and the full duplicate source audit remain external references by hash rather than unnecessary published payload.
