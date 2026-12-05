# GSD dataset import and erase atomicity — 2026-12-05

## Source and ownership

Successor to `80ff51874eefdd5681abf42b2dd263c412712faf` on
`fix/gsd-next-core-a81ecac4`, implemented and tested in the isolated Mac2
workspace `/Users/m1/builds/gsd-next-core-a81ecac4`.
Conversation `conv-a81ecac4a0fd467489df337f56ebd9e5`; Core owner
`agent-ba82755d15094045b6ed9346a7f1cb52`.
This change uses the existing GSD model, original SQLite tables, GRDB writer,
task identity namespace, backup codec and synchronization outbox.

## Product behavior

Import now performs one original database transaction across live tasks,
Archive, Trash, custom smart views and active-task outbox writes. A failure
in any participating table or queue insertion rolls the entire database
change back. Merge reads all current live/recovery identities inside that
transaction and applies the original importer reference-remapping algorithm,
extended to Archive and Trash. Competing writers can no longer be overwritten
because an earlier fetch omitted their IDs.

Replace preserves omitted companion arrays; explicit empty arrays clear
their respective tables. Duplicate/conflicting task placement is refused
without deleting existing data. Existing left-out task deletes and queued
create/update cancellation remain in the same transaction, with the original
server dataset generation resolved from that task's transaction-current
queue rows. Queue payloads are the actual persisted active rows.

The existing planned-date presence helper resolves an unread value before
Replace clears its source table. Explicit clear and explicit value retain
their existing meanings. Original rich-content bytes, dependency and parent
references, recovery timestamps, and the legacy endedAt:null decoder path
are retained.

Erase clears the original live, Archive, Trash, smart-view and outbox tables
together. UserDefaults preferences and reminder effects occur only after
database success. The Store FIFO remains held through erase's reminder
cancellation so a later queued creation's reminder cannot be cancelled by
the preceding erase. Failed import or erase retains previously committed
Undo receipts; successful Replace/erase invalidates them before releasing
the Store FIFO.

## Repository contract

`TaskRepository.importDataset(replacing:stores:prepare:makeQueueItem:)`
receives the original repositories in `TaskDatasetStores` and a
`TaskDatasetImportPlan` prepared from transaction-current identities.
`TaskRepository.eraseDataset(stores:)` owns the complete erase transaction.

The GRDB implementation verifies all participating repositories share its
writer; a mismatched writer or unsupported repository is refused before
mutating any store. The explicitly existing NoopSyncQueueRepository remains
supported. Custom TaskRepository wrappers must delegate each complete
method to the original implementation. The default implementations fail
closed; sequential fetch/save/delete fallbacks do not implement this
contract.

TaskImporter has an overload accepting an already parsed ImportResult.
Parsing, import size limits, lenient decode, validation and original UUID
generation remain the original paths. No database or engine was added.

## Native evidence

All runs used Swift 6.4 on Mac2 with the original GSDKit package, original
GRDB 7.12.0 resolution, two Swift jobs and the isolated existing scratch path.
The per-run result files bind source hashes before and after execution,
record the exact command and retain child-reaping evidence. All three runs
were terminal, source-unchanged and had no remaining owned process-group
members.

| Retained run | Result |
| --- | --- |
| dataset-atomic-red | 9 test functions / 28 parameterized cases against unchanged 80ff518 product; 43 regression assertions established the real partial-write/admission failures. |
| dataset-atomic-green1 | 38 test functions / 67 cases selected. All 42 new cases and 24 of 25 directly affected legacy cases passed. One legacy fixture failed with unsupportedStore because it supplied RecordingQueue while asserting original SQLite outbox rows. |
| dataset-atomic-legacy-fixture | The one legacy fixture was corrected to use the original GRDBSyncQueueRepository. Its existing assertions remained and two queue-preservation assertions were added. This single targeted case passed on identical product source. |

The qualification is **66 passes from green1 plus the one targeted fixture
pass**, covering all 67 selected cases. It is not a claim that green1 exited
successfully or that a new full 67-case invocation was run. The only compiled
input changed between those two runs was
`GSDKit/Tests/GSDStoreTests/TaskStoreEnqueueTests.swift`.

The 42 new cases cover injected failures in every participating table,
original queue failure, rollback with an existing Undo receipt, successful
payload/recovery-stamp preservation, omitted versus empty companions,
transaction-current cross-store ID collisions and reference remapping,
mismatched database writers, cancellation after database commit,
postcommit erase effects, nine planned-date presence combinations,
conflicting placement, reopening an on-disk original SQLite database after
failure, and the original legacy null-timer decoder.

Existing affected wrappers delegate the new complete transaction. Their
prior assertions remain; the logging test expects the new single import
entry point rather than the old tasks-only replace method.

### Retained hashes

Evidence directory:
`/Users/m1/builds/gsd-next-core-a81ecac4-evidence`.

| File | SHA-256 |
| --- | --- |
| dataset-atomic-red.log | c72a60ee3ac728ee61242270e41365255f592e8a9ca4d8af00521ceff66631ed |
| dataset-atomic-green1-result.json | c5938cb2ac57ca75c78669c0cd320206bbaf7a43d79bb880fd3ac6b2c689f12d |
| dataset-atomic-green1.log | 5c81fdb87fa4400ecb5b013509db56b7fd8dc4e732ead8eb3d7b1b897c8173f8 |
| dataset-atomic-legacy-fixture-result.json | 3a6c3fee03efec6ac5ceba1f5ce09f6ffa457119fde147629a51aee134f56aa8 |
| dataset-atomic-legacy-fixture.log | 8ed6a0f618e3b7c5d68d3c106d00ca939ea3f710affcb7cd81b74a7b4f5d522d |

## Limits and integration

The transaction covers the original SQLite tables. UserDefaults has no
throwing transactional write API; preferences are applied after database
commit and before mutation publication. This is not crash atomicity across
SQLite and UserDefaults. Cloud-library metadata and server dataset-generation
resets continue through the existing app caller boundaries.

The accepted planned-date 147-case evidence plus two targeted diagnostics,
Wire50, sentinel24, canonical Undo40, boundary13 and long-running 24-hour
evidence were retained. This scoped change does not claim native UI behavior,
a new whole-app acceptance run, TestFlight acceptance, or distribution.
