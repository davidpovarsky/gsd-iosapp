# GSD automatic archive: current-row eligibility

## Result and scope

The automatic sweep now rechecks the original `AutoArchive` predicate on the
transaction-current task before recording an archive or server delete. A task
reopened, moved to Saved, or given an ineligible completion date after the
selection snapshot remains live. A selected task that remains eligible is archived
with its current fields and exact rich-content bytes.

This change is limited to `GSDKit/Sources/GSDStore/TaskStore.swift`, two focused
test fixtures, and this report. The original repository, model selector, queue
encoding, generation rules, retry policy, backup APIs, and manual archive policy
are unchanged. Base: `36d53680c4842e297a6826ae8ffc410d3846a1b5`.

## Reproduced defect

The original sweep fetched tasks, selected completed tasks older than the configured
cutoff, then called the current-row archive command for each selected task.
That command correctly preserved the current row, but did not verify that the
current row still qualified for an *automatic* archive.

The tests pause only the actual repository's completed `fetchAll` result. While
that snapshot is held, acknowledged commands or writes update the original GRDB
database. The original snapshot is then returned unchanged and the sweep runs once.
The reopen and Saved scenarios use the shipped commands; completion-date changes
use the original repository to represent persisted pull/import updates.

The fixture covers one store, two stores sharing a writer, and two stores with
separate pools on the same synthetic database where relevant. It controls the
snapshot/write interleaving and neither mocks persistence nor retries product calls.

## Implementation and preserved behavior

The public manual `archive(_:)` delegates to a private conditional overload with
an always-true predicate. The shared archive body retains its original transaction,
one mutation clock, generation resolution, queue failure mapping, callback, and
postcommit reminder cancellation.

For an automatic sweep, the original selection time, calendar, and settings are
captured once. The same unchanged selector evaluates a singleton containing the
transaction-current row inside the existing `makeArchive` closure. If the row
no longer qualifies, a private sentinel unwinds the transaction and queued-mutation
cleanup. Only that sentinel is caught as a successful skip.

The predicate runs before generation resolution, mutation-clock evaluation and all
writes or effects. Matching queue-row decoding and queue capability checks still
precede the callback, as in the unchanged repository. Therefore an ineligible task
with a malformed matching queue payload or an unsupported queue can still fail.
The separately specified policy for a decoded but conflicting generation is to
skip an ineligible row before resolving that generation.

A skip does not end the sweep: later selected eligible tasks continue normally.
Rows that were not selected initially do not join the current sweep. Settings
changes or midnight crossing during a sweep do not change its original selection
boundary. Eligible tasks still use their own original mutation timestamp, even
when that timestamp occurs after the selection date.

## Actual native verification

The original Swift package ran in the existing isolated Mac2 workspace with
Xcode 27.0 / Swift 6.4. The original one-job build setting, fetch concurrency of one,
test scheduling, and 550-second supervisor deadline were retained. No simulator,
UI suite, archive build, release, or accepted soak was rerun.

| Phase | Actual result | Classification |
|---|---|---|
| Original RED1 | Compilation failed; zero cases executed | Fixture referenced `ArchivedTask.archivedAt`; original field is `stampedAt`. The one member reference was corrected, and this log remains separate. |
| Original RED2 | 13 functions / 26 cases: 12 failed, 14 passed; 34 assertion issues | 11 original eligibility/data-preservation failures plus 1 separately specified skip-before-generation policy failure. |
| Candidate GREEN1 | 28 functions / 41 cases passed, zero failures | The identical 26 corrected cases plus 15 affected original controls. |

The 15 original controls comprise eight original selector boundary cases, four
original sweep cases, and three manual archive transaction/effect controls. The
candidate output reports 20 Store functions in three suites and eight Model
functions in one suite. Parameterized cases total 41.

The original failures include reopening, moving to Saved, missing/recent/exact-cutoff
completion dates, a selection crossing midnight, and continuing after a skipped
candidate. Passing controls verify current title/description/subtask/rich bytes,
manual API acceptance, queue rollback for bound and unbound tasks, deletion after
selection, unsupported queue and malformed payload precedence, generation behavior,
Noop callback behavior, cancellation after a late fetch, and postcommit effects.

GREEN1 completed at 2026-12-04 15:09:55 UTC with exit 0, 67.259 seconds total.
All 355 source/test/package/lock hashes matched before and after the run; the
candidate differs from RED2 only in `TaskStore.swift`. At 15:10:27 UTC the native
process inventory was empty and the Mac slot was released to the other owner.
The closed Store and Model test bundles were independently hashed.

## Evidence and identities

Evidence root:
`/mnt/development/projects/evidence/gsd-autoarchive-eligibility-ffe07-20261204`.

| Item | SHA-256 |
|---|---|
| Original TaskStore | `50511cfa2425422ae4654e9d8bc32cc86bd475a361a3de6e23fbc36107b11927` |
| Candidate TaskStore | `8c005a6d31738cfe825824a0b7b8e63d270538408c31390b77a8a5182435df67` |
| Corrected test fixture, unchanged RED2 to GREEN1 | `647a896ec6493a59734ba73acd2066b6da958c862574ef679696411d33a5b5ab` |
| Support fixture, unchanged | `5136a7da45a87bacbbb93bdfbe5d47e16cea28f08f9ce52e7876cce410c1799e` |
| Raw original RED1 log | `aac77cf58d050c60e99d2f5978db98d2f6b4ae6a19385fbcbe1d691d738257dd` |
| Raw original RED2 log | `bc12978529ceefce25de6462c44815b78f327d10fe2b9704a16d7442217fac8a` |
| Raw candidate GREEN1 log | `b468c0b4c42657db55a96e73d23f88c53348f2b5dece4ff74f9ddcea2f565545` |

`red2-classification.json` preserves the disjoint 11-defect/1-policy classification.
`green1-classification.json` records the actual function/case list and source,
raw-log, closed-process and compiled-bundle evidence. `product-edit-proof.json`
reverses the five exact edited spans back to the original source and binds unchanged
repository, queue and fixture files. `verification.json` and
`sealed-receipt.json` bind the final source commit to the retained evidence.

## Remaining limits

This is local per-task transaction correctness. It does not add cross-device
arbitration, settings/database atomicity, batch rollback, restart, fairness, a new
archive rule or a retry mechanism. Earlier successful archives still remain
committed if a later candidate fails, matching the original sweep.

The earlier Saved 45/46 SQLITE_BUSY failure, its separate diagnostic receipts,
and the existing bounded-contention limitation remain open. Cross-store asynchronous
reminder ordering also remains open. This focused gate does not accept the full
application, native UI, physical devices, performance/load gates, or TestFlight.
