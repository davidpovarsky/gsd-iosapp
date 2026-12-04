# Proposed live-archive transaction

## Allocation and exact boundary

Base: af0d0078fca4ce5c8c6098ced47710458406a03b. Proposed branch: fix/gsd-live-archive-atomic-20261204. Production scope is TaskStore.archive and an additive live-command protocol/implementation in ArchiveRepository.swift, plus documentation of the existing archive error. No product code is edited until root and peer design review.

The explicit archive(_:at:) overload is a backup/import authority and stays byte-identical. The convenience archive(_:) repository method also stays unchanged. General restore, permanent delete, import/backup code, AutoArchive selection, TaskRepository, SyncQueueRepository, model engines, schemas, UI/host/native-owner adapters, and retry settings are outside scope.

Fresh ownership, Asana, Git, process, and Mac checks are preserved in the external evidence directory. The original native owner remains active on UI/Watch/release. The other completion agents own Lorvex work, not this lane.

## Original behavior and concrete failure paths

The shipped Archive/Settings controls, background refresh, after-clean-sync hook, and signed-out application path call runAutoArchiveSweep, which calls TaskStore.archive. There is no claim here that the archive list currently has a direct manual archive button.

TaskStore.archive currently acquires its FIFO, checks cancellation, fetches the current task with a stale-argument fallback, resolves generation through a separate queue read, reads the clock once, and invokes the explicit archive move. It then enqueues the delete and clears create/update rows through another transaction. On a queue failure it attempts a separate restore and throws archiveNotRecorded; on success it cancels the reminder.

This leaves three concrete data-preservation gaps:
1. An edit accepted after the external fetch can be overwritten in the only archive recovery row, while its queued write is later cleared.
2. A repeated archive uses the stale argument after the live row disappears, replacing recovery bytes and renewing archivedAt.
3. A failed outbox write requires compensating restore. That can overwrite an independent newer live row or destroy an existing archive row that preceded the attempted command. The move, delete receipt, and clearing are not one rollback boundary.

The original explicit timestamp API is intentionally capable of importing absent rows and historical stamps. Those semantics must not become the live command's fallback.

## Proposed additive API

Add to ArchiveRepository, with a default implementation that fails explicitly for unsupported custom repositories:

    func archiveLiveTaskAndEnqueue(
        id: String,
        queue: any SyncQueueRepository,
        makeArchive: @Sendable (Task, [SyncQueueItem]) throws
            -> (archivedAt: Date, item: SyncQueueItem)
    ) async throws -> Task?

A small public AtomicArchiveMutationError enum records unsupportedRepository, unsupportedQueue, mismatchedQueue, invalidMutation, and queueNotRecorded. Keeping this marker local to the archive boundary allows the Store to preserve the existing localized archiveNotRecorded error for an outbox failure, without misclassifying row/generation errors.

Only the original NoopSyncQueueRepository and a GRDBSyncQueueRepository whose backing writer matches the archive writer are supported. The existing read-only usesSameWriter helper is reused without change. Unsupported/mismatched queue capability is checked before any clock, row mutation, or callback. Each production Store already constructs its task, archive, and queue repositories on one AppDatabase writer. Separate Store pools are supported when each archive/queue pair shares its own writer on the same file.

The task repository is not a new hidden write participant. The archive repository owns the transaction-current task read and complete move, matching its existing persistence responsibility. Custom TaskRepository wrappers do not supply the archive row; custom ArchiveRepository wrappers must explicitly implement the new contract.

## One original GRDB transaction

Use one existing dbWriter.write transaction, with the original connection busy policy and no new retry loop:

1. Fetch TaskRecord by id inside the transaction. If absent, return nil immediately. Existing archive rows, deletion rows, queued generations, and all their raw bytes/stamps stay untouched. No clock, queue ID, callback, or reminder is emitted.
2. Decode the current row. For a real queue, load all queued entries for this ID, across pending/failed statuses; for Noop use an empty list, matching its original all() result.
3. Call makeArchive(current, queued). The Store closure first uses the original per-ID generation resolver, then reads its clock once and builds the original delete item, carrying the complete current task as payload. The same Date is returned as archivedAt. No new task ID or recurrence allocation occurs.
4. Validate the item's task ID, delete operation, and exact task payload, including rich-content UTF8 bytes. Reject an invalid contract before writing.
5. Construct the original ArchivedTaskRecord from current plus archivedAt and save it. If both live and archive rows exist, the live row wins for a successful new archive. Delete the live row, failing closed if the expected row was not deleted.
6. For a real queue, save the original SyncQueueRecord delete and remove only this task's create/update rows using the existing writes(of:) selector. Keep earlier deletes and other tasks' rows unchanged. Noop performs neither queue write nor clearing, preserving its supported behavior.
7. Read back the archived row inside the transaction and return its original decoded, SQLite-normalized Task. A missing/decode failure throws and rolls back rather than fabricating a result.

Any archive-row or live-row failure escapes and rolls back the whole write. Any outbox encode/insert/clear failure is classified as queueNotRecorded and rolls back the whole write; the Store maps only that marker to TaskStoreError.archiveNotRecorded. Both bound and unbound archive queue failures already refused the original operation, so there is no new best-effort archive path. A transaction-aborting SQLite failure must remain a failure, not allow later statements outside the transaction.

No compensating restore remains in the live command. No update timestamp or task fields are changed by archiving. The original archive timestamp and queue timestamp encoding rules remain in their original record/item constructors.

## Store behavior, errors, clocks, and effects

The Store keeps its existing queued-mutation FIFO and cancellation check at admission. It passes a Sendable captured clock into the factory. Generation resolution precedes that one clock read; conflicting/ambiguous binding refuses with its original error and zero clock/effects. The successful delete payload is exactly the transaction-current task, preserving B-47.

A nil live result is an intentional no-op. This differs from the old stale-input fallback: it cannot recreate or restamp recovery data, renew retention, queue a second delete, or cancel a reminder for an absent task. Explicit backup restoration still uses archive(_:at:) and can import absent tasks with historical stamps.

After a committed nonnil result, emit onMutation once and cancel the task's reminder once. Release the FIFO before awaiting reminder publication. There is no postcommit cancellation guard that would hide a committed operation's effects. Cancellation before admission/commit produces no partial state; a callback-triggered cancellation after commit still permits the original reminder cancellation.

The successful command retains one Store-clock reading. A failure before the transaction/factory is reached may no longer consume the old outside-transaction clock reading; this is documented failure-path timing, not a new deadline. SQLite BUSY/LOCKED remains an explicit possible error under the original immediate-error policy. No automatic archive retry or general load closure is claimed.

## RED plan before production edits

Use the original actual-GRDB fixtures and source, without client retries:

- Repeated stale archive: archive the latest persisted rich task, retain the full raw archive row and its original stamp, advance the injected clock, then repeat with an old caller snapshot. Prove stale recovery bytes, renewed age, and duplicate side effects on the original source; require a no-op after the repair. Restore through the original repository to show the retained data remains recoverable. Cover one Store, two Stores/one writer, and separate pools.
- In-flight acknowledged edit: use the existing obsolete-read gate on original Store.archive and an actual independent editor Store. If the editor is acknowledged first, its title/rich/current state must survive in the archive. When the candidate removes that external read, the gate may instead report archive completion first; the later editor must return missing, and no acknowledged edit is lost. Keep parallel caller initiation and report the observed order.
- Initially absent/trash-only target: preserve every table, clocks, callbacks, and reminder events. The explicit backup API remains a distinct positive control.
- Real archive-insert, live-delete, delete-queue insert, and create/update-clear ABORT triggers. Seed preexisting archive recovery when useful so the original compensation's destructive effect is visible. Require full before/after row and outbox equality on failure, with no success effects; cover both bound and unbound queue errors.
- If needed to prove newer-row compensation overwrite separately, use a test-only original GRDB transaction observer after the archive-only commit to inject a newer row from a separate connection. This is diagnostic only; do not add product hooks. It is not required if the above actual rollback/recovery counterexample already establishes the gap.

No RAISE trigger or timing hook is represented as real device load.

## Focused GREEN and preserved controls

New tests cover transaction-current raw rich bytes and all task fields; live-wins precedence; repeated/missing no-op; one clock; exact payload; pending/failed generation resolution and conflict; preservation of unrelated writes and old deletes; successful Noop; unsupported/mismatched custom queues and unsupported ArchiveRepository; row/queue/clear rollback; postcommit observation; and cancellation before/after commit. The real separate-pool cases must report raw BUSY if one occurs; no retrying test client or relaxed acknowledged-write assertion is permitted.

Run original ArchiveRepositoryTests (5) and TaskStoreArchiveTests (7), plus the directly affected delete-payload, reminder, queue-clearing, and selected backup-stamp controls. Do not replay accepted full suites, soaks, UI, or release gates.

Five precise existing test bodies require honest adaptation to the new transaction boundary:
- TaskStoreEnqueueTests.archiveEnqueuesDeleteAndRestoreEnqueuesUpdate: use the original same-writer GRDB queue instead of RecordingQueue; preserve its exact delete/update operation expectations and actual original restore call.
- TaskStoreQueueClearingTests.failedArchiveKeepsEverything: replace the unsupported FailingClearQueue injection in this case with a real SQLite clear-abort trigger; retain its row/queue expectations and existing localized error. Other uses of the wrapper remain unchanged.
- The three archive-specific TaskStoreWriteOrderTests currently assert split calls and compensating restore. Replace their obsolete separate-call assertions with real transaction state/failure assertions of the same intent: archive plus delete recorded together, a queue failure preserves live/recovery/queue, and an archive-row failure queues nothing. Keep all create/delete/import/upsert ordering tests and their helpers unchanged unless an unused declaration needs no change.

Do not claim those adapted tests are unchanged original assertions. Preserve their original source and the exact diff in evidence.

## Explicit limits and open follow-ups

The auto-archive selector still reads its eligibility snapshot before invoking archive. This scope preserves the current task it archives but does not recheck completion age or Saved eligibility atomically. A concurrent reopen after sweep selection is a separate policy gap, not claimed fixed.

General restore, import/backup transaction boundaries, direct repository convenience archive semantics, cross-store asynchronous reminder ordering, unsupported external adapters, physical native validation, and TestFlight remain separate. The previously preserved Saved45/46 SQLITE_BUSY failure and traced-scheduling caveat remain open. No production data or existing native-owner worktree is used.
