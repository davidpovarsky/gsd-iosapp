# Atomic completion and recurrence proposal — 2026-12-04

Status: design only, before product edits and before the focused RED gate.
Owner: agent-e1f176b10cc642a8a92c90a69a5cdda8 / chat-08791f8b64f94ed8846bca1688908f56
Conversation: conv-ffe07ff435bd42b8822960d4fe2aed3c
Base: 26c7b17da623aedb0bec356f8357c45991b99216

## Isolated ownership

Worktree: /mnt/development/projects/worktrees/gsd-completion-atomic-ffe07-20261204
Branch: fix/gsd-completion-atomic-20261204
Production scope: GSDKit/Sources/GSDStore/TaskStore.swift (toggleComplete and a private action-ID cache only), GSDKit/Sources/GSDStore/TaskRepository.swift (one additive multi-row transaction seam, documented protocol default, implementation).
Focused tests: new completion tests/support under GSDStoreTests, one forwarding method in SavedAtomicTestSupport if reusing that scheduling adapter, and the necessary original queue-fixture substitutions described below.
No RecurrenceEngine, model, schema, SyncQueueRepository, global busy policy, general save/saveEdits/persist, rank/focus, UI, host, Watch, intent handler, notification handler, or release edits.
Fresh ownership evidence: 09:47:16 and 09:54:26 UTC; original e58 native/UI owner active; root released completion inspection without any source edit. QL-11-FLOW remains open.

## Original behavior and defect

TaskStore.swift 434–458 reads the persisted parent outside the queued critical section, falls back to the caller if absent, commits its update/outbox, invokes parent reminder effects, then computes and independently persists an optional recurrence successor/outbox. A competing edit can be overwritten; a deleted parent can be recreated; two overlapping reads can both complete; child failure can leave the parent completed and its callback/reminder already emitted.

This remains a toggle, not an idempotent completion command. The current persisted completed flag determines the transition. Two successful serial toggles complete and reopen. A recurring false-to-true transition creates one successor; true-to-false creates none. Outer Watch/intent/notification/bulk prechecks remain out of scope and do not become an atomic idempotent command.

The original RecurrenceEngine remains the sole constructor and date authority: calendar month-end clamp, daily/weekly/monthly advancement, root lineage, cloned rich-content bytes/tags/dependencies/description, independent reset checklist IDs, unchanged estimate/notification policy, reset completion/reminder/timer state.

## Transaction design

Add a deliberately separate TaskRepository requirement, provisionally:
mutateTaskAndInsertSuccessor(id:queue:transform:makeQueueItem:).
The transform takes the transaction-current Task and returns (task: Task, successor: Task?).
The queue factory takes each Task, its .update or .create operation, and that task ID's existing queue rows.
The result contains both SQLite-normalized persisted rows and a separate successful-enqueue flag for each.
A missing live parent returns nil without transform, clock, ID factory, queue, callback, or reminder work.

The default protocol implementation throws existing AtomicTaskMutationError.unsupportedRepository. No unsafe multi-call fallback.
Supported queue combinations remain explicit original GRDBSyncQueueRepository using the exact same writer, or NoopSyncQueueRepository. Unknown/custom queues and mismatched writers fail closed before mutation, as the existing atomic seam does. This explicit configuration boundary may precede Saved/missing handling for unsupported configurations; production constructors use the supported pair.

Reuse the original bounded whole-transaction retry helper unchanged (four total attempts, 10/20/40 ms cancellable backoff, primary SQLITE_BUSY/LOCKED only). Each attempt enters a fresh original GRDB IMMEDIATE write, re-reads the live parent and per-ID queue generations, and applies original domain rules. No new timeout, connection configuration, retry client, schema, or global FIFO.

Within that write:
1. Fetch/decode current parent; absent returns nil.
2. Transform current row; Saved refuses with the existing error. Preserve every unrelated field.
3. Validate returned parent identity and optional distinct successor identity.
4. For each row in parent-then-successor order, resolve queued generations for that row ID using original pending and failed entries (including deletes), build/validate its existing queue encoding, then save the queue and task row.
5. Parent uses update, never upsert. Successor uses insert, never upsert; an active ID collision throws and rolls the entire transaction back, including parent/outboxes. A same-parent successor ID is an invalid mutation. Archive/trash ID allocation policy is unchanged; this scope does not introduce a new global identity namespace.
6. Re-fetch both written TaskRecords inside the same transaction for SQLite-normalized committed snapshots; missing or decode failure throws and rolls everything back.

Existing bound versus unbound queue behavior is preserved per row. Bound enqueue failure is fatal and rolls back both rows/queues. Unbound enqueue failure remains original best effort; the task row may commit without that row's outbox, and no callback is emitted for that failed enqueue. The normally new successor has no existing binding and is normally unbound, even when the parent is bound. No parent-to-successor generation inheritance is introduced. Explicit tests must distinguish this policy from fatal child-row and bound-child-queue failures.

## IDs, clock, and effects

Use one private Sendable action-local lazy ID cache (Synchronization.Mutex is available on the existing iOS/macOS/watchOS 26 package platforms). The injected parent successor-ID factory is called only if an attempt actually transitions to completed. Preserve its existing evaluation even for a nonrecurring completion: spawnNext's newID argument is evaluated before it returns nil. Reopen, Saved refusal, and missing-row no-op do not evaluate it. Once allocated, retain that ID across retries. Keep a lazy ordinal pool of original IDGenerator-generated subtask IDs, passed through the existing RecurrenceEngine subtaskID closure; never regenerate admitted child identities on a retry. Failed attempts can allocate an unused ID, but no failed attempt emits a callback or persisted child.

Proposed narrow clock policy preserves original successful-attempt evaluation count and semantic stamps: one task clock for parent completedAt/updatedAt and child createdAt/updatedAt, followed by one original queue clock for each queued row (two readings for nonrecurring completion/reopen, three for recurring completion). Saved refusal still consumes the task clock before the Saved guard; a truly missing row is intentionally a no-op with zero clock reads. Every retry re-reads the clock and current state. This avoids quietly replacing existing queue timestamps with the task timestamp. If root selects a shared-clock contract instead, record that decision and its observable change before edits.

All callback/reminder effects move after successful commit. Preserve their relative parent-first order: parent enqueue callback (if successful), cancel parent on completion or schedule parent on reopen, then successor enqueue callback (if successful), then schedule successor. They use the normalized committed snapshots. Release the existing Store queued-mutation FIFO before asynchronous reminder work; no post-commit cancellation check may suppress effects for an already committed action. Cross-store asynchronous reminder ordering remains a separate open limitation.

The necessary ordering change is explicit: successor generation and both durable writes must now happen before the first callback/reminder, not after the parent reminder. Factory-call counts, recurrence content, and relative post-commit callback/reminder order are preserved; their former pre-commit timing is intentionally removed.

## Focused original RED and candidate GREEN

Use real original GRDB repositories, queue tables, normal immediateError busy policy and actual concurrent callers. No synthetic persistence and no test-client retry.

Required scenarios:
- Controlled old external-read races with an intervening persisted title/rich/checklist edit, Saved move, and actual delete tombstone. Candidate may finish before the competing operation because it removes the old external-read seam; assertions follow the actual observed order and forbid stale overwrite/resurrection.
- Two concurrent toggles across one Store, two Stores sharing one writer, and two Stores using separate pools on the same database. Successful double toggle ends reopened with one successor, one parent update per acknowledged toggle, and exactly one child create. Original barriers release on reads or operation completion so the new implementation is not forced through a removed seam.
- Deterministic parent-row, child-row, bound-parent-queue, and bound-child-queue SQL aborts: all original entity/outbox bytes retained, no callback or reminder. Explicit parent/child unbound enqueue failures retain the original best-effort contract.
- Active successor-ID collision and same-parent collision fail closed with no partial parent update.
- Retained failed/delete binding, conflicting generation, Noop queue callback semantics, unsupported queue and mismatched writer refusal.
- Current-row completion/reopen, stale caller preservation, Saved refusal, no missing-row creation, original recurring clone/reset/lineage/month-end behavior.
- Advancing-clock and injected-ID counters verify the original successful-attempt counts, including nonrecurring completion and reopen.
- One controlled post-transform transient error may exercise original whole-transaction retry and ID/subtask-ID stability, explicitly labeled as an injected retry fault; it is not an actual load or lock benchmark. Product callers execute once. Cancellation-before-admission and post-commit effects must remain distinct.

Original affected controls selected from TaskStoreDepthTests, TaskStoreTests, TaskStoreReminderHooksTests, TaskStoreEnqueueTests and ReminderActionHandlerTests; do not replay broad suites or prior 24-hour tests.
The original enqueue-spawn test currently uses RecordingQueue. Replace only its fixture with original same-writer GRDB queue and read the same asserted operations from that queue.
Notification complete happy-path and complete background/foreground/foreground-during-action fixture paths also currently use RecordingQueue/LoggingQueue. Use the already existing originalQueue option and callback observation while preserving exact original assertions and event ordering. Leave ignored/unknown-action fixtures and failure injection untouched.
New wrapper support must delegate the new transaction seam to real GRDB; it must not split or emulate persistence.

## Existing wrapper and release boundaries

App/GSDApp.swift 87–97 constructs the real shared-writer Task/queue repositories. Hanlin and native hosts use that Store. Standalone test/probe wrappers in Acceptance/NotificationScope/NotificationScopeAcceptance.swift, scripts/app_intent_scope_probe.swift, scripts/reminder_scope_probe.swift and scripts/watch_gate_probe.swift do not currently forward the existing or proposed atomic seam. Root/native owner must coordinate their adapter updates separately; this lane will not edit their active files or silently claim those gates passed.

Prior Saved acceptance remains exactly scoped: original candidate 45/46 FAIL with explicit SQLITE_BUSY; isolated 3/3 PASS; traced 46/46 PASS with unchanged product/assertions. The earlier untraced cause remains unknown, tracing perturbs scheduling, and bounded contention can still return an explicit error. This completion work does not close a general load gate or the asynchronous reminder ordering issue. It is not a native/UI/TestFlight release acceptance.
