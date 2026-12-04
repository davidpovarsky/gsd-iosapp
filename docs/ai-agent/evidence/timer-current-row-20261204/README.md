# Atomic current-row timer actions

## Scope

Conversation: conv-ffe07ff435bd42b8822960d4fe2aed3c

Agent: agent-e1f176b10cc642a8a92c90a69a5cdda8

Branch: fix/gsd-timer-current-row-20261204

Base: 06a4a4999f005eb0f4430225bb04596d09b0cd21

The product diff is limited to TaskStore.startTimer, stopTimer and a private timestamp-stamping option whose default preserves every existing caller's behavior. The original repository transaction, TimeTracking engine, model, schemas, UI and host remain unchanged. approved-scope.json records the live ownership audit, actual shipped callers, source authority and coordinator scope.

Each action now reads and mutates the persisted task inside the reviewed atomic row/outbox transaction. Starting uses the current Saved guard and running-entry guard. Its new entry ID is allocated once before all retries. Stopping closes the currently persisted running entry, as the existing API intends, and recomputes completed seconds before flooring to whole minutes. It preserves existing notes when the supplied notes are nil and retains an explicitly empty string.

The timer transform reads the injected clock once per transaction attempt that reaches the transform. That Date is used for the interval boundary and updatedAt; the private helper leaves that timestamp intact only for the two timer call sites. No time is captured before a possible wait/retry, so a newly observed session is not closed using an earlier pre-wait timestamp. Existing generation binding, queue rollback, bounded SQLite busy recovery, cancellation and postcommit callbacks remain in the unchanged seam.

An absent current task produces no mutation, queue row or callback. The existing alreadyRunning, notRunning and savedItemRequiresReturn errors remain. Stopping a running timer on an already Saved task remains supported by the original Saved-list action.

## Native evidence

| Phase | Job | Actual result |
| --- | --- | --- |
| RED on original product | job_10cea1246c6c | swift exit 1; 6 functions, 13 cases; 11 failing, 2 passing; 44 issues |
| GREEN on candidate | job_1434aec9fc55 | swift exit 0; 10 functions, 17 cases in 3 suites passed |

RED finished 2026-12-04 07:39:29 UTC. GREEN finished 07:41:44 UTC, reporting 0.319 seconds of test execution after the original package build. The wrapper tool's successful completion is distinct from the actual swift exit recorded in the result files.

The new test file is byte-identical in RED and GREEN. GREEN additionally runs the original three timer depth tests and the original stale/current-Saved refusal regression. The package manifest, dependency lock and previously reviewed repository remain unchanged.

### Reproduced outcomes

- All six original start/start and stop/stop cases, across one store, two stores sharing a writer and two separate pools on one SQLite file, acknowledged both operations and wrote two queue rows/callbacks. The scheduling adapter held two actual GRDB reads and released the second only after the first action completed. The atomic implementation forwards directly to the real repository; all six cases now report one success and the appropriate original alreadyRunning or notRunning error, with one row update/outbox/callback.
- Original start and stop recreated an already-deleted parent. Both now leave it absent with no queue or callback.
- Current-row/session cases preserve title, notes, exact rich bytes, children, dependencies and completion state. Stop closes the current running entry while preserving the old completed entry; the 59 + 61 second fixture proves sum-then-floor produces two minutes. A stepping clock records one read in the candidate; the original path made another read for its separate queue enqueue.
- The actual held-writer baseline returned SQLite 5 after one write attempt, leaving only the preexisting generation-binding row. The candidate succeeds after three original product attempts, reads the clock once after obtaining the writer, retains the lock holder's newer fields, and adds one interval and one bound queue row with one callback. The two final queue rows are the unchanged preexisting failed binding plus the single new update.
- Saved refusal/allowed Saved stop, nil and exact-empty notes, and original Noop queue callbacks all pass.

The tests contain no client retry, synthetic replacement for stored rows, changed busy policy or extra native test replay. The held lock is released from traced BEGIN attempts; its two-second guard only prevents a broken harness from retaining its own synthetic writer indefinitely. The start ID's single allocation is explicit in the source; the native test checks the single persisted interval and original ID size, without claiming to instrument the ID generator.

## Source and log binding

- Candidate TaskStore SHA256: 742036a6329a9184c3540528f3b275a5854c5a5b2a30912da651fa8378062568
- Unchanged TaskRepository SHA256: 359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a
- Unchanged TimeTracking SHA256: 0acf040800d7780559b76777a68a41f4ba3848353487c40b2b085f02c0681a38
- New regression SHA256: c198961a33bdf05f9d3e5042f8af6b0c9ae76e9f361da312dbc3c80fede1d29f
- Existing scheduling barrier SHA256: a26cbe25d60899d9d47ba05d9dfd312d68eb98779de3d395bf3bb0c6d5a93961
- RED raw log SHA256: 0029349a32a18e098f6412b54e308dad04157250e33a8c5e75eb58812c8c49e5
- GREEN raw log SHA256: 4ad73084a610368af498da33846d4054035b5011299e24d7fb8eafc915c6a59d

The gzip files retain exact raw log bytes. Source transfer manifests, original start/result JSON and native-log-transfer-proof.json preserve command, source and exit provenance. Mac2 live process/space inventories were clear before both runs; only this worker's reserved source/cache and synthetic temporary databases were used.

## Explicit remaining work

The existing Saved transition methods still have a separate split-read/write concurrency gap: a concurrently queued moveToSaved can overwrite a timer that committed after its earlier read. This timer-only patch does not close those reverse-direction Saved/timer races. A separate scoped transition change must preserve committed-row returns, exact Undo snapshots and reminder effects.

The original maxTimeEntries = 1000 guard is still absent from startTimer and requires a separate existing-limit follow-up. Snooze, editor merge, UI acceptance and TestFlight remain outside this patch. QL-11 and the overall project remain open; accepted long-running suites were not replayed.
