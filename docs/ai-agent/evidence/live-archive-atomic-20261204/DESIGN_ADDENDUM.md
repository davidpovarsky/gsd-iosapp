# Live archive design addendum

This addendum refines DESIGN.md (309842071ea702f7cf9392ced403f0cc40fd3f2e24b91a849f7aaa4f1267c876) before production changes. Base remains af0d0078fca4ce5c8c6098ced47710458406a03b; production files remain unchanged.

## Existing selector and queue decoding

The existing SyncQueueRecord.writes(of:) predicate is exact SQLite taskId membership and operation != delete. Reuse it unchanged, including its handling of unknown non-delete operation strings; do not describe it as an exhaustive create/update enum check.

Original Store.resolvedGeneration reads and decodes every queue payload before the per-ID Swift filter. The new live command deliberately isolates unrelated malformed payload JSON: read ordered SyncQueueRecord values, filter record.taskId == id using the original Swift String equality, and only then call toDomain(). This retains the existing NFC/NFD-equivalent task-ID generation grouping, including its asymmetric relationship with byte-sensitive SQLite row identity and clearing. It does not replace that grouping with SQL equality. No improvement to the all-record metadata scan is claimed.

A malformed matching payload still refuses before the factory/clock, including a canonically equivalent matching taskId; a malformed unrelated payload remains byte-for-byte untouched and does not block this command. This is a narrow, explicit error-isolation change. SQL/record decoding failures remain failures. Native controls will cover unrelated/matching malformed payloads, canonically equivalent task IDs and unknown operation clearing.

## Exact factory payload and queue identity

The new public repository boundary validates item.taskId UTF8 identity with the requested ID, delete operation, nonnil payload, and original Task equality. In addition, compare Data from a fresh local JSONEncoder configured only with sortedKeys and its default Date encoding. The current Task and payload have the same original Codable schema. This deterministic comparison covers every encoded string scalar/array, distinguishes canonical-equivalent but byte-different values, and does not lose sub-millisecond Date differences. No shared encoder, GSDJSON strategy, serializer output, persisted Task record or wire encoding is changed.

The comparison is validation only; original ArchivedTaskRecord and SyncQueueRecord constructors still produce all persisted bytes. Contract mismatch throws invalidMutation before any write. Encoding errors remain pre-write failures and are not mislabeled as queue persistence errors. Focused controls will alter title, description, tags, subtask strings, dependencies, parent ID, rich content and task-ID Unicode representation, plus a sub-millisecond Date, and require no state/effects.

Before writing with the original real GRDB queue, reject an already-persisted queue item ID as invalidMutation. This prevents SyncQueueRecord.save from overwriting an unrelated or same-task existing row. The check and insert share the same write transaction. The Store still uses its original fresh ID factory; no ID algorithm is changed. Noop does not access or modify retained queue rows, so it does not acquire a synthetic collision restriction for a queue it does not persist.

## Capability and cancellation boundaries

ArchiveRepository conformers and forwarding references were audited separately from TaskRepository. In this base the only production implementation is GRDBArchiveRepository. The only custom conformer is test-only TaskStoreWriteOrderTests.LoggingArchive. App/GSDApp.swift and the existing Acceptance/scripts constructors instantiate GRDBArchiveRepository directly; the app's archive and sync queue share the same AppDatabase writer. No active native-owner wrapper is changed. Unsupported/mismatched capabilities fail before the live-row/missing check; this explicit boundary can differ from old custom-repository error precedence.

Cancellation guarantees are limited to actual observed/pinned behavior: the Store checks cancellation after FIFO admission; GRDB's original async write cancellation and transaction rollback guards remain authoritative; any thrown failure rolls back the transaction. A check at admission alone is not a promise that cancellation arriving at every later instant must prevent commit. There is deliberately no postcommit cancellation guard suppressing successful callbacks/reminder cancellation. Tests cover cancellation before admission and cancellation triggered by the committed mutation callback. Queue-step encode/insert/clear errors retain the archive queue marker; other original transaction errors propagate.

## Scope unchanged

Only the additive ArchiveRepository live seam, TaskStore.archive and its accurate contract comment, focused tests and evidence are proposed. Explicit archive(_:at:), convenience archive(_:), restore, backup/import, auto-sweep eligibility, TaskRepository, SyncQueueRepository, GSDJSON, schemas, native-owner/UI files and retry policy stay unchanged. The original Saved contention failure and cross-store reminder ordering limits remain open.
