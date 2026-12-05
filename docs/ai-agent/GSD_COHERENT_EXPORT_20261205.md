# GSD coherent original backup snapshot — 2026-12-05

## Source and behavior

Successor to b06fdbde79510fc567bad090161bc3f5b9057117 on
fix/gsd-next-core-a81ecac4. Core owner:
agent-ba82755d15094045b6ed9346a7f1cb52, conversation
conv-a81ecac4a0fd467489df337f56ebd9e5.

TaskStore.exportJSON previously used its observed task array, followed by
separate Archive, Trash and custom-view repository reads. A task already
committed to the original database could therefore be omitted until the UI
observer delivered it. The separately read stores could also represent
different placements of a task across a concurrent transition.

Export now enters the existing Store FIFO and calls
TaskRepository.readDataset(stores:isCurrent:). GRDBTaskRepository validates
the original same-writer capabilities and reads live tasks, Archive, Trash
and custom smart views in one original GRDB read-only SQLite transaction.
The existing record decoders, ordering and recovery timestamp mapping are
used unchanged. No task database, task engine, persistence table, formatter
or backup codec was added or replaced.

TaskDatasetSnapshot is an immutable return value from that read. Custom
repositories must delegate one complete original read; the default protocol
implementation refuses unsupported repositories. Mixed database writers are
refused before any table is read.

## Context and side effects

The issuing Store scope is captured before the first queued await. It is
checked after FIFO admission, inside the original read between table groups,
and again after the read returns. A queued export cannot adopt a replacement
account's scope. A context invalidated during a read or after reading but
before delivery throws TaskDatasetMutationError.contextChanged. Existing
account/session callers continue using invalidateUndoReceipts to advance
that Store's scope; export itself never invalidates it.

Cancellation before admission or after the read returns provides no backup.
The original nonthrowing preference values are captured while the Store
owns the FIFO. Export makes no task, queue, recovery, smart-view, preference,
reminder or mutation-callback writes and preserves valid existing Undo
receipts.

The SQLite snapshot is transactional. UserDefaults preferences remain a
separate original store; this change does not claim a cross-storage crash
transaction. App, cloud-generation, Hanlin and TaskExport formatting/
validation paths are unchanged.

## Native evidence

The original b06 product with the first four new test functions reproduced
14 real failing cases: immediate committed rows were omitted, and mixed
database components were accepted. The original failure is retained.

The candidate ran **15 test functions / 28 cases**, all passing: **23 new
cases plus five directly affected original export tests**. Native test time
was 0.387 seconds. The same-source run was terminal, source-unchanged,
child reaped and had no remaining process-group members.

| New cases | Boundary |
| --- | --- |
| 6 | Immediately export a committed original Store or second-repository write, across unread/clear/value planning presence, without starting or waiting for the observer. |
| 3 | Preserve live, Archive, Trash, Saved placement, rich-content UTF-8, custom views and recovery stamps across all planning-presence forms. |
| 4 | Refuse an Archive, Trash, custom-view or queue repository from another database. Both original databases remain unchanged. |
| 1 | Export preserves a committed Undo receipt and all original rows/outbox entries. |
| 2 | A second original SQLite connection commits an archive/trash transition after the live SELECT established a WAL read snapshot; the backup remains entirely before that transition, and the next snapshot sees it entirely after. |
| 1 | Context invalidation during the original database snapshot refuses every row. |
| 1 | Account invalidation after the complete original read but before delivery refuses the old account's backup. |
| 1 | Export waiting behind an original Store mutation cannot adopt a replacement context. |
| 1 | Cancellation before admission returns no backup and changes nothing. |
| 3 | Original SQLite rows containing legacy endedAt:null timers retain their persisted bytes and original decoded values in live/Archive/Trash exports. |

The existing five selected cases verify the original web envelope, complete
round trip, top-three picks, Saved notes/return and Store export/import round
trip. Their test sources and assertions were not changed.

The tests use the original GSDKit package, original GRDB 7.12.0 resolution and
Swift 6.4 on Mac2. The candidate used a retained one-job runner to coexist
with the UI owner's existing one-job Xcode build. Test requirements,
resource admission, timeout, source manifests and reaping checks were
unchanged; the earlier two-job runner remains retained.

### Exact evidence

Directory: /Users/m1/builds/gsd-next-core-a81ecac4-evidence

| Artifact | SHA-256 |
| --- | --- |
| export-snapshot-red-result.json | b1e85245bc434583b589ac992cfa37524f13eaa90adaab6ce489282978350b46 |
| export-snapshot-red.log | 866a4f40be4056c5bbf25ff814cfe3a497759ef158b53eda8be1c6859dbfd57b |
| export-snapshot-green-result.json | 4badc2a7e3ecc30b1f61e86aa584ac7b7c120d7375e3477e541edc5fb8351990 |
| export-snapshot-green.log | 628726548d433f7ab21caaa5414e55be1ac85fb6c6aabb985a6b079fbc83ad66 |

Before source work, an unexpected missing tracked app Package.resolved and
its parent directory were recorded. Only that exact file was restored from
the sealed b06 commit (4588 bytes,
SHA-256 58e17aa7dab5355a03c5e7f18e0f3ec68e00f875fbb4c22884bf4282097db775).
No cleanup owner or cause was inferred. The existing documented storage
helper's scoped pin markers now protect the exclusive Core source and
evidence roots; no helper, global policy or another owner's paths changed.

Accepted earlier planned-date, Wire, Undo, dataset and long-running evidence
was retained. This source/read-path qualification makes no native UI,
release or TestFlight acceptance claim.
