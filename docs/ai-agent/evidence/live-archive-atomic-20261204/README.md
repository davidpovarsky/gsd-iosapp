# Live archive: atomic recovery row and delete outbox

Base: af0d0078fca4ce5c8c6098ced47710458406a03b. Branch: fix/gsd-live-archive-atomic-20261204. This packet covers the live TaskStore.archive command and the additive original GRDBArchiveRepository transaction. It is not native UI, server deployment, load-gate or TestFlight acceptance.

## What failed and what changed

The original live command read a task, moved that snapshot into the archive, then recorded the server delete in a second transaction. A failed enqueue attempted a separate restore. An acknowledged editor between the read and move could lose its content; another archive call could replace the sole recovery row and renew its retention age; a queue failure could destroy an older archive recovery row during compensation.

The current live task, archive movement, delete payload, generation, original non-delete queue clearing and normalized readback now share one original GRDB write transaction. A missing live task is a no-op. Successful callbacks and reminder cancellation follow commit. There is no compensating restore or added retry loop.

The explicit archive(_:at:) backup/import overload and convenience repository archive(_:) remain byte-identical. General restore, backup/import, TaskRepository, SyncQueueRepository, GSDJSON, models, schemas, UI and native-owner adapters are unchanged.

## Original RED and candidate GREEN

| Phase | Product | Result | Raw log SHA256 |
| --- | --- | --- | --- |
| RED1 | Original | Compile-only fixture error: new test used original: instead of the existing openedAs: label; no tests ran | 2e15644fa3bf3c7c4c5ecd93ec01f05358cc43be627df1cd4f760a2522db63ae |
| RED2 | Original, only that test label corrected | 12 functions / 29 cases: 14 failures, 15 passes, 43 assertion issues | e65b6681efcb3ab3c2ee921cc0a23d999b18c75e1ed08a4dd5802a6fe6c9b8d5 |
| GREEN1 | Store 659257df / Archive 39571b38 | 40 functions / 70 cases passed, zero issues | 9e25fb44fada1dcd5a6ee81f4f280d8b871a9d76042f06fb3e98d063d0223087 |

RED2 separates 13 data-preservation failures from one newly specified error-isolation policy: two acknowledged concurrent edits lost, three repeated recovery replacements/restamps, two missing/trash-only tasks creating archive data, six queue failure/compensation cases destroying prior recovery, and one unrelated malformed-payload isolation case. All 15 controls passed. The RED1 fixture compile failure is preserved separately and is not product failure evidence.

GREEN1 ran the same corrected 29 cases, 20 new public-boundary controls, and 21 original or explicitly adapted controls. Runtime was 0.517 seconds after the original package build; total command time was 31.216 seconds. The original command/deadline, 158 source/test/package hashes, before/after receipts, and compressed raw logs are included. No client retry, global busy-policy change, full-suite replay or soak replay was used.

The old external-read gate permits an actual editor acknowledgement before the original archive and exposes its loss. The candidate removes that read; both writer configurations report archive-finished first and the later editor returns false. This proves the scoped ordering and no false acknowledgement in that observed outcome; it is not a simultaneous lock/load benchmark.

## Covered behavior

The gate covers complete task and rich-content preservation; raw archive/outbox bytes on rollback; unchanged retention age on a repeat; missing/trash-only no-op; live-row precedence over older recovery; one clock; pending/failed generation and conflicts; NFC/NFD-equivalent ID generation grouping; original legacy non-delete clearing; unrelated-row preservation; Noop; unsupported/mismatched backends; factory payload byte differences; queue-ID collisions; archive/live/queue/clear ABORT and queue ROLLBACK; failed normalized readback; and cancellation before admission or from the committed callback.

Existing ArchiveRepositoryTests (5), TaskStoreArchiveTests (7), archive delete-payload and reminder tests, other-task clearing, and the original backup timestamp control pass. Five archive-specific test bodies were adapted honestly: RecordingQueue becomes the actual original same-writer queue; the old clear-failure wrapper becomes an actual SQL trigger; three obsolete split-call/compensating-restore order checks become actual transaction state/rollback assertions. Their original hashes and exact changed files are bound in test-adaptation-proof.json. Unrelated tests/helpers remain unchanged.

## Deliberate contract boundaries

- The new public live seam supports the original same-writer GRDB queue and original Noop queue. Custom ArchiveRepository conformers must implement it; the default fails explicitly. Capability checks precede the missing-row check.
- Ordered raw queue records are filtered with the original Swift task-ID equality before payload decoding. This preserves canonical-equivalent ID generation grouping. An unrelated malformed payload JSON no longer blocks the command; malformed matching payloads still refuse before the clock. All-record metadata scanning remains.
- The original SQLite writes(of:) selector is reused exactly: matching SQLite task ID and operation != delete, including unknown non-delete operations.
- Factory payload validation combines original Task equality with a local sorted-key/default-Date JSONEncoder comparison. It does not mutate the shared GSDJSON encoder or change persisted wire bytes. Existing queue IDs are refused before real-queue writes. Noop leaves retained queue rows uninvolved.
- The original archive refusal policy applies to bound and unbound queue errors. Only queue encoding/insertion/clearing maps to archiveNotRecorded; row/generation/readback failures remain distinct.
- Admission cancellation and original GRDB cancellation/rollback behavior remain authoritative. Cancellation at every possible later instant is not promised to prevent commit. No postcommit cancellation guard hides committed effects.

## Ownership, evidence and remaining work

The main native owner remained active throughout. App/GSDApp.swift and the Acceptance/scripts constructors use the original GRDB archive directly; the only custom archive conformer in this base is the existing test LoggingArchive. No active owner file or job was modified.

The Mac2 core job ended at 11:46:43 UTC. A later closure inventory found no own native process and a separate unrelated compilation, which was left untouched. Raw ownership/inventory evidence is retained outside the repository; compact references avoid publishing unrelated operational command payloads.

Auto-archive still selects eligibility before invoking this command. A concurrent reopen or Saved transition after selection is an open policy issue, not fixed here. General restore/import atomicity and cross-store asynchronous reminder ordering remain open. The earlier Saved first-candidate 45/46 SQLITE_BUSY failure, later isolated/traced results and trace scheduling caveat remain distinct and unresolved as a broad load gate. Original immediate-error archive contention can still surface an explicit error.

Root owns integration/publication and the existing native owner owns app acceptance and TestFlight. Resume from this sealed core change and the referenced original receipts; do not repeat accepted broad suites or reuse these core results as UI/release credit.
