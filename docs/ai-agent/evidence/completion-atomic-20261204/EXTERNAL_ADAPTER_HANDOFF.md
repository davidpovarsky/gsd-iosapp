# External adapter handoff — no owner-file edits

The production App/GSDApp.swift constructor passes GRDBTaskRepository and GRDBSyncQueueRepository over the same AppDatabase. It reaches the supported new transaction path. Hanlin uses that Store. No shipped production repository decorator was found in the scoped source audit.

These standalone acceptance/probe TaskRepository decorators exist in the base and do not forward either atomic requirement:

| File | Decorator | Observed use relevant to this delivery |
| --- | --- | --- |
| Acceptance/NotificationScope/NotificationScopeAcceptance.swift | ControlledRepository | Complete and snooze scenarios; comments/barriers refer to a second external Store fetch |
| scripts/app_intent_scope_probe.swift | IntentRepository | Complete intent scenarios; suspended repository-read/upsert instrumentation needs owner review |
| scripts/watch_gate_probe.swift | SuspendedRepository | Complete Watch command scenario with suspended-read instrumentation |
| scripts/reminder_scope_probe.swift | ReminderRepository | Reminder canonical-read probes; inventory only, no completion call observed in this file |
| scripts/share_scope_probe.swift | ShareRepository | Share capture/title and archive/delete probes; inventory only, no completion call observed in this file |

This does not assert that all five gates fail. The first three contain observed completion scenarios affected by the new transaction seam. The other two are recorded because they conform to the same protocol; their current unrelated paths retain their old behavior. No probe gate was run or relabeled by this lane.

## New completion requirement

Exact public protocol signature (Task is GSDModel.Task):

```swift
func mutateTaskAndInsertSuccessor(
    id: String, queue: any SyncQueueRepository,
    transform: @Sendable (Task) throws -> (task: Task, successor: Task?),
    makeQueueItem: @Sendable (Task, SyncQueueItem.Operation, [SyncQueueItem]) throws -> SyncQueueItem
) async throws -> (task: Task, enqueued: Bool, successor: Task?, successorEnqueued: Bool)?
```

A repository decorator must delegate the whole call to its real GRDB base, preserving the closures and queue identity. It must not reconstruct the transaction through fetch/upsert/enqueue calls. The protocol default intentionally throws AtomicTaskMutationError.unsupportedRepository. A complete forwarding body is:

```swift
try await base.mutateTaskAndInsertSuccessor(
    id: id, queue: queue, transform: transform, makeQueueItem: makeQueueItem)
```

Use GSDModel.Task in the wrapper's signature if its imports also expose the concurrency Task type.

## Existing single-row requirement

Notification snooze and previously delivered Store mutations use this existing requirement:

```swift
func mutateTaskAndEnqueue(
    id: String, includingTaskGraph: Bool, queue: any SyncQueueRepository,
    transform: @Sendable (Task, [Task]) throws -> Task?,
    makeQueueItem: @Sendable (Task, [SyncQueueItem]) throws -> SyncQueueItem
) async throws -> (task: Task, enqueued: Bool)?
```

Forward it without splitting the original transaction:

```swift
try await base.mutateTaskAndEnqueue(
    id: id, includingTaskGraph: includingTaskGraph, queue: queue,
    transform: transform, makeQueueItem: makeQueueItem)
```

The controlled interleavings must be re-evaluated by their active owner: completion no longer performs the old second external fetch, and row writes no longer call a wrapper's standalone upsert. Preserve the original account/dataset refusal and callback assertions when choosing a corresponding scheduling seam. Do not hold a real database transaction open merely to emulate an obsolete read barrier, or weaken existing account-switch checks.

Exact wrapper hashes and inspected entry points are bound in external-adapter-source-proof.json. This handoff is a source-level integration obligation, not a native/device acceptance result.
