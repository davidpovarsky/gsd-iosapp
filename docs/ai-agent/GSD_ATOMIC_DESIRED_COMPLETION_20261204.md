# GSD atomic desired completion

## Delivery boundary

**Draft source delivery; the aggregate concurrency/QL gate remains open.**

This change adds `TaskStore.setCompleted(id:completed:)` and routes the shipped `bulkComplete` operation through it. The comparison with the requested state now occurs against the current row inside the existing atomic completion transaction. The original toggle and recurrence implementation remains shared.

The complete candidate gate is **not a full pass**. Its first execution passed 39 of 41 cases and failed two concurrent cases. A single, separately recorded diagnostic of the two affected functions passed all nine cases on unchanged product code with transaction tracing. That narrower result does not erase the first failure or establish guaranteed success under contention.

Base: `5a6bc23c3a409174d25c593df9f7e931bfc1f21e`.
Only product file: `GSDKit/Sources/GSDStore/TaskStore.swift`.
The original repository remains SHA-256 `5086c092e15008c67b3fbbe0d06113cba207c97d44d552231923402235e74f56`.

## Reproduced problem and implemented behavior

The original bulk operation selected tasks from an observable snapshot, compared each snapshot's completion bit, and conditionally toggled the persisted row. An acknowledged edit between snapshot delivery and the operation could make it toggle an already completed row back open, or skip a row that had been reopened. Two requests to complete the same task could also behave as two toggles.

The new public API is:

```swift
public func setCompleted(id: String, completed: Bool) async throws
```

The existing private completion operation now accepts an optional desired state. A nil desired state retains the public toggle's original inversion behavior. A supplied state is compared inside `mutateTaskAndInsertSuccessor`, after current-row loading and before the domain clock, identity factory, queue generation, row writes, or effects. A private matching-state sentinel unwinds the original transaction and Store queue before returning success.

When a change is needed, the original domain transform, RecurrenceEngine, successor/checklist identities, per-ID queue binding, normalized readback, and postcommit effects run unchanged. The bulk selection and partial-result accumulation also remain unchanged; only its stale conditional/toggle is replaced by an unconditional desired-state call.

### Observable contract

| Situation | Result |
| --- | --- |
| Current completion already matches | Successful no-op; no timestamp, identity allocation, queue entry, successor, callback, or reminder action |
| Current completion differs | Original atomic parent update and optional successor insertion, with the original queue and effect behavior |
| Current live row is absent | Original nil/no-op behavior; no recreation from a caller snapshot |
| Saved item already matches | Successful no-op |
| Saved item would change | Original `savedItemRequiresReturn` refusal and original domain-clock ordering |
| Unsupported repository/queue pair | Original capability error; the matching-state shortcut does not bypass admission |
| Real cancellation, database, generation, or queue error | Original propagation/rollback policy; only the private matching-state sentinel is caught |

Actual changed operations retain two clock reads without a successor and three with a successor. Queue clocks remain independent. The original identity factory is still evaluated on an actual completion even when no recurrence successor is produced. Reopening allocates no identity. No-op resolves no queued generation, including conflicting retained generations.

The repository's existing four-attempt BUSY/LOCKED retry and 10/20/40 ms backoffs are unchanged. These sleeps are not an elapsed deadline. There is no client retry, global timeout increase, or new database busy policy. Existing unbound queue statement best effort and fatal transaction-abort behavior remain inherited from the original repository.

The original source contract explicitly permits an error after contention recovery is exhausted: [TaskRepository.swift](../../GSDKit/Sources/GSDStore/TaskRepository.swift), `mutateTaskAndInsertSuccessor` and `retryDependencyTransaction` (unchanged SHA-256 above), retries only SQLITE_BUSY/SQLITE_LOCKED while fewer than three pauses have been consumed, then rethrows the original error. The direct Store API remains `async throws`; [TaskStore.swift](../../GSDKit/Sources/GSDStore/TaskStore.swift), `bulkApply`, records a thrown error as that task's failure and continues its original partial-result policy. Thus callers can receive SQLITE_BUSY, directly or as a bulk failure. This is the existing implementation/error contract, not evidence that every concurrent request meets the stronger all-callers-succeed acceptance assertions. Those assertions remain intact and their failed full-gate result stays open.

## Evidence and exact test scope

All data and process work used isolated synthetic databases and the original Swift package on Mac2. Tests use actual GRDB repositories and queues. The snapshot adapter only withholds later observation emissions after delivering an actual initial snapshot; it does not fabricate database reads or persistence.

| Phase | Actual result | Interpretation |
| --- | --- | --- |
| Original RED1 | Compilation stopped; zero cases executed | Swift Testing could not expand a throwing key-path expression in the new fixture helper |
| Original RED2 | 3 functions / 12 cases: 9 failed, 3 controls passed | Three stale-toggle, three stale-skip, and three concurrent bulk counterexamples; original product unchanged |
| Candidate full gate | 17 functions / 41 cases: 39 passed, 2 failed | Direct separate-pool completion surfaced SQLITE_BUSY; a separate-pool bulk result contained a failure whose message was not printed |
| One traced diagnostic | 2 functions / 9 cases passed | Same parallel callers/assertions and unchanged product/retry policy; trace and exact bulk outcomes added only to the two affected functions |

The RED1 correction precomputes the same `allSatisfy` Boolean before `#require`. All 12 original case bodies remain unchanged. The final diagnostic fixture preserves every expectation and requirement from the full candidate fixture; only transaction/clock-policy/outcome logging is added.

The full candidate selection comprises the 33 cases in the new desired-state fixture and eight cases from four existing functions:

- `TaskStoreBulkTests.bulkCompleteMarksAllComplete`
- `SavedTransitionTests.savedOnlyStoreRetainsDataWithoutActiveQueriesOrReminders`
- `TaskStoreCompletionAtomicTests.twoConcurrentTogglesReopenAndSpawnExactlyOnce`
- `TaskStoreCompletionAtomicTests.completionPreservesOriginalClockAndFactoryCounts`

The added controls cover matching open/completed/Saved rows with conflicting retained generations; desired true and false across one Store, two Stores sharing one writer, and separate pools on one file; actual Trash/Archive removal; bound parent/child queue failures; child insertion failure; transaction-wide RAISE(ROLLBACK); supported Noop queue; unsupported custom queue; cancellation before admission and after commit; and Store queue release after a no-op.

The original accepted completion, observer, archive/restore, UI, and endurance suites were not replayed.

## Contention diagnostic and remaining limitation

All 12 observed writer-policy records reported `busy_timeout = 0`, matching the original immediate-error policy. Each separate-pool pair recorded three BEGIN IMMEDIATE attempts across its two writers: one effective state change committed, and the later matching request rolled back the private no-op sentinel. Both callers in all three bulk modes reported completion with empty failure arrays. The unchanged assertions verified one effective mutation, one recurrence successor when applicable, and no duplicate queue/effect counts.

The diagnostic's separate-pool observations were:

| Request | First mutation COMMIT statement | Other writer's retry BEGIN | Matching request ROLLBACK |
| --- | ---: | ---: | ---: |
| Desired false | 20.001 ms | 44.955 ms | 46.591 ms |
| Desired true | 22.221 ms | 44.974 ms | 47.199 ms |
| Bulk complete | 14.798 ms | 90.390 ms | 91.731 ms |

Times are elapsed from that fixture's trace origin, not product latency benchmarks. Statement/profile tracing and a smaller suite can perturb scheduling. The earlier direct SQLITE_BUSY remains an observed contention failure. The earlier bulk error was not logged and is not retrospectively assigned a cause. Final parent/outbox contents alone do not prove that both callers succeeded.

The first failed full-gate Products were preserved before the diagnostic. Original raw logs, result hashes, source bindings, preparation timeout, and independent whole-session closure remain distinct. No diagnostic rerun was used to obtain a pass.

## Evidence references

Evidence root:
`/mnt/development/projects/evidence/gsd-desired-completion-atomic-ffe07f-20261204`.

| Evidence | SHA-256 |
| --- | --- |
| Design | `275e10de128407bb88f5feeddac68a34cf1b60279fe1b47f8359c5c696d078c0` |
| Exact product inverse proof | `6ac231e6368cf5f17a3f180d40b9d74991ab16d4b86238a993269d1a312d8498` |
| Original RED2 result | `696ee75193a5094821cbdcaaaaab234d8e15953c06ff01cf82566e6a782eb479` |
| Original RED2 raw log | `7b3e64153c7280b650db719a4b812840f54de80c7f18ef6ce9c1b5bedeb4b891` |
| Full candidate result, FAIL | `baa810de950182851f0595826fa18e36e354c66a6230a76a2e67d59d5d3e7d2d` |
| Full candidate raw log | `ae673d4a83941ff1debdc1f84857ef7e5f7dc6ad421e23336b6cc75e7308a807` |
| Failed full-gate Products preservation | `4c76f3a377d4086097c83642bb4f33713de449ad5dda1a1307f584b5edf96562` |
| Diagnostic result | `25f52f94d569658b0c95aff990d6e49577ea9e7c64ccb2596b8b9ef2c16a6b8a` |
| Diagnostic raw log | `1a91f4be673a230e97331f1f74202f37286f137da37120c450396e72f29c0ad2` |
| Diagnostic classification/trace | `23d409143c26ba73de55f19f5d0ccf60e83563ce39c47a76413613d5cfb7dbff` |
| Product source peer | `c67dac0122bcf0c8e373d26f38f9463b14565a84cedc97d42e7fbdf1ae722919` |

## Consumer handoff and exclusions

The VIZ owner retains both consumer files:

- `Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDTaskWorkspaceMutations.swift`
- `Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDHanlinHost.swift`

Their desired-completion commands should call `setCompleted(id:completed:)` unconditionally after existing ID, Saved, and authority admission. Replacing a toggle inside the old completion-state conditional would leave the stale-skip defect open. These consumer changes and their UI/native acceptance are not included here.

Canonical planned-date schema, existing Saved contention, asynchronous reminder ordering across Stores, unobserved-ID bulk selection, and unresolved external probe forwarding remain separate work. This delivery does not change repository/model/queue/retry/observer engines, general save, UI, or host adapters, and it does not close a general contention/load gate.
