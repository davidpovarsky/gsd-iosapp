# Dependency transaction contention recovery — 2026-12-04

Owner: gsd_product, conversation conv-ffe07ff435bd42b8822960d4fe2aed3c.
Base: 928e34138851d285e359a2b6f15e36ede2e142bc.
Branch: fix/gsd-dependency-busy-retry-20261204.

## Problem and change

The preceding atomic dependency patch prevents acknowledged lost edges and invalid cycles, but an actual separate SQLite writer can return SQLITE_BUSY to the application immediately. Its first cross-pool gate used an explicit test-client retry; those raw results remain in ../atomic-dependency-20261204 and are not presented as application retry behavior.

This change retries the complete original GRDB atomic dependency transaction on primary SQLITE_BUSY or SQLITE_LOCKED only. It permits four total attempts with cancellable 10, 20 and 40 millisecond waits. The 70 millisecond sum is requested backoff, not a wall-clock deadline. Every attempt starts a fresh IMMEDIATE transaction and re-reads the current target, prerequisite graph and account-generation binding before any queue or task write. The original global immediateError policy, schema, general upsert path, engines, package manifest and dependency lock remain unchanged.

Cancellation is checked before each attempt and after an error; the backoff sleep is cancellable. There is no cancellation check after a successful commit that could suppress its mutation callback. Exhaustion returns the original database error. Existing bound rollback, unbound best effort and Noop queue behavior remain covered.

## Actual native RED and GREEN

Both phases used the original GSDKit package in the reserved Mac2 directory /Users/m1/builds/gsd-dependency-ffe07f-20261204, with its existing private build/cache. No simulator, app UI, release job or other agent's directory was used. Synthetic task IDs and disposable databases were used.

RED: SentinelX job_01a7d4985a99, finished 06:31:09 UTC, actual swift exit 1. The new heldWriterIsRetriedWithoutClientRetry test on unchanged base repository source failed with SQLite error 5: database is locked while executing BEGIN IMMEDIATE TRANSACTION. The new test source was unchanged between RED and GREEN.

GREEN: SentinelX job_8c4576e59731, finished 06:34:06 UTC, actual swift exit 0. The native run passed 26 test functions / 30 parameter cases in five suites. Build plus execution took 15.838 seconds; the Swift Testing run took 0.497 seconds.

| Scenario | Observed result |
| --- | --- |
| Held writer released after the second real BEGIN attempt | Success on attempt 3; current title, notes and rich content preserved; one queue item and one callback |
| Writer remains held through the policy bound | Four attempts, explicit SQLite error 5, no task/queue/callback changes |
| Cancellation after the second BEGIN attempt | Two attempts, CancellationError, no delayed write after releasing the lock |
| Writer commits a reciprocal dependency before release | Attempt 3 re-reads the graph and rejects the cycle |
| Writer commits a second account generation before release | Attempt 3 re-reads the queue and rejects conflicting generations |
| Disjoint additions: one store, two stores/one writer, two stores/separate pools | Both acknowledged edges retained in all three cases |
| Reciprocal additions in the same three modes | Exactly one success and one cycle rejection in all three cases |
| Existing stale-row, missing/deleted target, no-op, rollback, generation and queue-capability tests | All passed |

The tests call the product mutation once. Test-client retries were removed from the six prior race cases. Held-writer scheduling observes actual GRDB BEGIN IMMEDIATE trace events and releases the real independent writer; it does not mock the product's database result. The fixture's two-second semaphore bound is only a cleanup guard, not a product timeout or success criterion.

## Provenance and review

The exact commands, timings, result codes and verified source hashes are in busy-red-start.json, busy-red-result.json, busy-green-start.json and busy-green-result.json. green-transfer-manifest.json records the transferred delta. Raw native logs are gzip-compressed without editing.

- RED raw log SHA256: 6f09f5b0f347f989db81769d04610236563c8bc2be8ae27081dd5db848b717e8.
- GREEN raw log SHA256: 1f6635dce0cb690383d8daafc4d50dd550583294e0696879b7032af0655b515d.
- Product TaskRepository.swift SHA256: 359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a.
- New held-writer tests SHA256: 9f6be882784b88328d074fdfc235f773d70b84fe30d7f367aec651f5c3ed588b.
- Race tests without client retries SHA256: caaaa5245e2d36e8b62bc55d9d4f9542df63301ef1f23f9754dc3abfedae432c.

Independent read-only review by parent worker auth_mcp inspected that exact product hash, the five held-writer tests and removal of client retries. It found no blocking defect in transaction scope, cancellation, retry classification, fresh validation or callback behavior. The reviewer did not edit files or rerun native tests.

These results establish the scoped core behavior. They do not close physical multiwindow, app UI acceptance, 24-hour soak, iPhone/iPad, archive, signing or TestFlight gates. Existing unrelated compiler warnings are retained in the unedited native log.
