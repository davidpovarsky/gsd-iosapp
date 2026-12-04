# Atomic Saved transitions — scoped correctness evidence

Owner: `gsd_product` / `agent-e1f176b10cc642a8a92c90a69a5cdda8`

Conversation: `conv-ffe07ff435bd42b8822960d4fe2aed3c`

Branch: `fix/gsd-saved-atomic-20261204`

Base: `52cd5494c86d2d4a830cf3e5191f708411122fb7`

## Result and remaining contention limit

The shipped Saved transitions now validate and mutate the transaction-current task together with its existing sync outbox. Undo receives the row normalized by SQLite from that same transaction, before a later caller or postcommit callback can change it.

The scoped atomic correctness gate passed: **17 test functions / 46 parameter cases** in the one instrumented follow-up. The product source, assertions, parallel callers, suite scheduling traits and original retry policy were unchanged from the first candidate run.

**The first candidate run remains a failed 45/46 gate.** One independent-pool caller returned an explicit SQLite BUSY error after the bounded retry policy. It did not acknowledge a write, and the other caller committed exactly one task update, outbox item and callback. The later isolated and traced passes do not erase that failure or prove that contention can never exhaust the retry budget. The earlier untraced lock duration/cause is unknown. General concurrent-load acceptance and UI/release acceptance remain open.

No timeout, SQLite busy policy, retry count, client retry or assertion was relaxed.

## Exact production scope

- `TaskStore.moveToSaved`, `returnToMatrix` and `undoMoveToSaved` use the existing atomic task/outbox seam.
- The private Store helper returns the task snapshot already produced by that seam; its existing callback timing remains after a successful commit.
- The repository fetches and decodes the just-updated row inside the same transaction. Missing or undecodable readback throws and rolls back the row and outbox. It never fabricates a fallback snapshot.
- The public repository protocol, task synthesized equality, schema, queue encoding and generation rules are unchanged.
- The original completed/running-timer refusal order precedes the already-Saved no-op.
- An already-Saved task returns its current persisted snapshot through a private sentinel before reading the clock or resolving queue generation. Its transaction and FIFO admission are released normally; no queue, callback or reminder effect occurs.
- A successful move to Saved reads the clock once per transform attempt and uses it for both `savedAt` and `updatedAt`.
- Return applies its original placement/date/notification resets to the current Saved row. Undo still requires equality with the exact committed Saved snapshot.
- A missing target produces the existing typed Saved refusal without recreating the task.

Only the original same-writer GRDB queue and explicit Noop queue are supported by the existing atomic seam. Unknown/custom or mismatched queues fail explicitly. This is tested and is not a silent outbox bypass. The shipped constructor uses the original GRDB task and queue repositories over the same AppDatabase.

Shipped callers inspected include Matrix/Sweep move-to-Saved actions, the Saved return editor and UndoToast. No App, UI, Hanlin, SDK, Watch, release or package/lock file changed.

## Original native evidence

All phases used the original GSDKit package on the separately reserved Mac2 workspace:

`/Users/m1/builds/gsd-dependency-ffe07f-20261204`

The exact commands, selected functions, hashes and actual subprocess exit codes are in each start/result JSON. The tool job's outer status is not used as the Swift result. All raw logs are stored losslessly as gzip with deterministic metadata.

| Phase | Original job | Actual result | Raw log SHA-256 |
| --- | --- | --- | --- |
| Clean original RED | `job_48c681c8f2ff` | Exit 1; 10 functions / 39 cases; 33 fail, 6 pass; 82 issues | `115806f9f9fbd8af02808638583e4f575901ea9cec9f548e5658a0e8111326bd` |
| First candidate full gate | `job_4586fd1da68e` | **Exit 1; 17 functions / 46 cases; 45 pass, 1 SQLITE_BUSY failure** | `62b4fdc9d4d1f78c495d4a29251f26b2051a910f80b5681bc76f73bbfd1c7923` |
| Approved unchanged-source isolated diagnostic | `job_05e7346d4555` | Exit 0; 1 function / 3 writer modes pass | `d746bcbcf349180c5cefc056a6466e4069ef14233af1fedf855fd8e3a01bce32` |
| One approved instrumented full gate | `job_01c5ca0951ef` | Exit 0; **17 functions / 46 cases pass** | `05aba8491503cab4abb25323e87e1601f788e9d07028a7be57f4ca1fac80a076` |

The clean RED uses base TaskStore `babbcb0e` and repository `359c0c05`. Both candidate gates and the isolated diagnostic use exactly the same product bytes:

| Source | SHA-256 |
| --- | --- |
| TaskStore.swift | `048ace15069e720e6edd0b34368a38ea080dfa12e30427dd622cd7589bdd2710` |
| TaskRepository.swift | `a8aec50374e6a7dfd904495a7d7b8aa6e318b039fb154a3cc56a005dcb4c1264` |
| Instrumented SavedAtomicTestSupport.swift | `f5d1fd5837c65ff144d4c3d66268ba985f0a259665404fea92d1323a52ba9e6c` |
| Instrumented TaskStoreSavedAtomicTests.swift | `0d3a65c78f2520970de510c4e3ad577cc07689af40e8a1d67304e8eb042adbf3` |
| TaskStoreSavedAtomicFailureTests.swift | `6059b2655f79edc9e82b3e7d09705a0a3b03243523a5049cc1722b5da87ade8f` |

The clean RED, first candidate and isolated diagnostic use untraced tests `e544e6c2` and support `da79e7aa`, preserved as `untraced-*.swift.gz`. Test-only instrumentation observes unexpanded transaction SQL, monotonic timestamps and SQLite profile estimates on the competing-save fixture writers. An exact reversal check and assertion-list comparison prove that the added observation is the only test change. Observation can influence timing, so this is recorded as a separate phase.

## Measured contention, without retrospective attribution

The original AppDatabase configuration leaves GRDB 7.12.0's `busyMode = .immediateError` unchanged. The two test pools use that same configuration. The existing atomic path retries the entire transaction at most four times, with requested pauses of 10, 20 and 40 ms. Those pauses are not a guaranteed wall-clock deadline: scheduling can delay an attempt further.

In the traced separate-pool case:

- Writer 0 began at 2.516 ms and completed its COMMIT profile at 97.774 ms: approximately 95.258 ms between those observed boundaries.
- Writer 1 attempted BEGIN at 2.521, 92.477 and 243.650 ms. Its third attempt observed the already-Saved row, then rolled back the no-op at 244.593 ms.
- Both callers returned the same committed task snapshot. Exactly one update, outbox item, mutation callback and reminder cancellation occurred.
- The same-writer cases each recorded two transactions: one committed write and one already-Saved no-op rollback.

The trace demonstrates actual retry recovery in this run. It does **not** measure the earlier untraced failure or identify its cause as host load, cold caches or the new readback. The failed result is retained in `contention-diagnostic.json`; complete events and counts are in `traced-gate-analysis.json`.

## Focused coverage

The new 39 cases use real original GRDB repositories and outbox storage. Their scheduling adapters delegate every data operation to those repositories; they do not implement fake persistence or test-client retry.

- Competing saves across one Store, two Stores over one writer and two pools over one SQLite file.
- Concurrent child additions and deletions around each of save, return and Undo; preservation of current title, notes, rich bytes, dependencies and timer history.
- Saved/timer interaction with the original typed refusal, plus Undo refusing a later edit.
- A postcommit competing edit proving that the returned Undo token belongs to its own commit, not a later fetched row.
- SQLite fractional timestamp normalization and one shared move-to-Saved clock reading.
- Already-Saved no-op with both original and Noop queues, retained conflicting generation entries, no clock use and no effects.
- Missing target and explicit unsupported queue behavior.
- Bound outbox failure, row failure, missing readback and invalid readback: transaction rollback with no postcommit effects.

Seven original Saved regressions also ran, covering existing refusal order, reviewed return placement, latest notes, deletion, same-clock-tick edits and persisted timestamp precision.

## Fixture corrections retained separately

The first attempt failed compilation due to two incorrect argument labels in the new test; no tests ran. The test-only correction and original log are retained under `fixture-error*`.

The next RED exposed the real regressions plus a new test oracle that compared original JSON wire dates directly with SQLite-normalized Date values. The queue already uses its original ISO-8601 codec, whose precision differs from SQLite. That one assertion was corrected to compare the original GSDJSON round trip of the authored task. The Undo token still must equal the actual persisted task. Product bytes were unchanged; a new clean RED was then recorded. Both the earlier log and exact fixture source are preserved alongside `wire-date-oracle-correction.json`.

## Coordination and limits

Fresh Asana, Heartbeat, Git and process checks confirmed ownership before work and again before diagnostic instrumentation. The active original native/rich/Watch/release owner remained untouched. Mac jobs started only after an idle process and disk check. Existing accepted 24-hour, 30,028-case and unrelated native gates were not repeated.

Independent source review found no blocking defect; the final sealed-commit review is recorded by the coordinator separately.

Async reminder operations remain outside the database transaction. The live scheduler reloads current state for scheduling, but cross-store cancellation/scheduling order is not made atomic by this patch. This remains an explicit notification-order limitation.

General save/saveEdits/updateSavedNotes, snooze, focus/reorder, broader workload latency, physical iPhone/iPad acceptance and TestFlight are outside this commit. QL-11 remains open. The explicit bounded SQLite contention failure is a retained concurrency limitation, not a completed load gate.
