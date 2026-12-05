# Conditional Undo in the original GSD engine — 2026-12-05

Owner: agent-ba82755d15094045b6ed9346a7f1cb52.
Conversation: conv-a81ecac4a0fd467489df337f56ebd9e5.
Base: d0f1a95bc75b8c14e0e606290a6fb3c253e94811.
UI ownership: visual_ui, original per-window UndoTaskController/UndoTaskToast.

## Contract

TaskStore.performUndoable(_:taskID:) takes UndoableTaskAction:
quadrant(Quadrant), dueDate(Date?), plannedDate(Date?), addDependency(String),
removeDependency(String), completed(Bool).

It returns TaskMutationReceipt? only after the original GRDB transaction commits.
A missing task or no-op returns nil. A receipt is Identifiable/Equatable by its issued UUID,
and exposes taskID, actual before/after Task snapshots, changedFields and the optional
actual recurrence successor. Its construction, issuing Store scope and one-use token are
internal. Snapshots are read inside the transaction after original storage normalization.
The renderer must not construct its own before/after pair.

TaskMutationField is public: urgent, important, dueDate, plannedDate, dependencies,
completion. Completion includes completed and completedAt. Only changed fields are inverted;
the original task's other current fields, including rich-content UTF-8 and timer history,
are retained. A quadrant operation that changes one axis records that axis only.

TaskStore.undo(_:) returns false without writes when the capability is consumed, issued
by another Store/scope, target is missing/moved, creation identity differs, relevant fields
no longer match, a recurrence successor changed or is referenced, or restored dependencies
are no longer valid. Persistence/queue errors throw. Current unrelated edits do not block
the inverse. This is a conditional field inverse, not a whole-row restoration.

TaskStore.invalidateUndoReceipts() invalidates outstanding offers. The original account/action
admission owner must call it when account admission changes, and must retain its existing
generation checks before applying/offering UI actions. Import Replace and Erase All invalidate
automatically. The API does not replace authentication or account admission. Offers stay in
the original per-window UI controller; no process-wide receipt broadcast is needed.

## Atomicity and original behavior

The additional TaskRepository.mutateTaskWithReceipt contract uses the existing database,
TaskWriteAdmission, bounded busy retry, TaskRecord, SyncQueueRecord and generation resolver.
It never implements a fetch/save fallback, resurrects a missing primary row or swallows
queue failure. Custom repository wrappers must delegate the entire method to the original
GRDB repository; the default is unsupportedRepository. Existing legacy APIs retain their
accepted contracts.

Recurrence creation uses the original RecurrenceEngine and retry-stable identity factory.
The original reminders and onMutation callbacks run after the complete commit, including
when cancellation arrives after commit. Cancellation before admission writes nothing.
Completing an already completed task consumes no timestamp, ID, queue row or Undo offer.

Undo of a recurring completion removes only its untouched generated successor. It retains
the full successor in the original Trash table, adds the original delete operation and
removes queued creates/updates that could recreate it, atomically with the parent's inverse.
A changed or newly referenced successor refuses the entire inverse. Undo of reopening
restores the prior completion without creating another successor. Active, archived or
trashed successor-ID collisions refuse creation atomically.

A date that normalizes to the same stored value rolls back even the timestamp and outbox.
Undoing the first plan on an unread legacy task writes an explicit clear: returning to
unread presence would omit the inverse from the established wire contract.

## Native acceptance

Apple Swift6.4, macOS27, authenticated Mac2.
Workspace /Users/m1/builds/gsd-next-core-a81ecac4.
Evidence /Users/m1/builds/gsd-next-core-a81ecac4-evidence.

undo-native1 retained the new test's actor-capture compilation failure; product compiled.
The fixture now sends only its MainActor TaskStore into async-let, preserving real concurrent
transactions. No product requirement or expectation was weakened.

undo-native2: 19 functions / 40 cases PASS in one invocation.
Started 2026-12-05T21:39:53.282979Z; finished 2026-12-05T21:40:58.906154Z.
The selected runtime finished in0.922s, with all40 cases passing. Source hashes were unchanged
before/after; child89374 reaped and no process-group members remained.
Raw log SHA256 a84af338cb94750c316de21c432c1132e0cee122b16b8e74cb9d9a5effb65149.

Checks cover all six action groups, actual current snapshots, unrelated edits, literal and
storage-normalized no-ops, relevant conflicts, missing/cyclic dependencies, archive/trash,
Store/scope/one-use identity, same-ID dataset replacement, Saved/creation changes,
original recurrence+reminders+Trash/outbox, successor text/Unicode/reference conflicts,
atomic queue/recovery fault injection, original generation binding/conflicts, unread planning,
missing/colliding IDs, two concurrent Store instances, reopening and pre/postcommit cancellation.

Command: swift test --filter TaskMutationUndoTests, pinned original package resolution,
owned scratch/cache. The original147+2, Wire50, sentinel24 and accepted24-hour evidence
remain retained and were not rerun here. This native Store acceptance is not app UI,
21-case product acceptance, signing or release acceptance. UI integration is a separate owner.
