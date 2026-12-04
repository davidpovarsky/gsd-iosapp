# Current-row subtask mutations — 2026-12-04

Owner: gsd_product, conversation conv-ffe07ff435bd42b8822960d4fe2aed3c.
Base: 1a6ad83b07bb982ea352a947a533387f04d274a3.
Branch: fix/gsd-subtask-current-row-20261204.

## Product correction

addSubtask, toggleSubtask and deleteSubtask previously modified the caller's complete Task snapshot and then persisted it. A lagging snapshot could revert a current title, description, rich content, completion state, dependency list or sibling checklist edits. A removed parent could be recreated. Two actions from the same old snapshot could both succeed while the last whole-row write discarded the other action.

The three actions now use the existing mutateTaskAndEnqueue boundary through the Store's renamed private mutateCurrentTask helper. Its documented contract is domain-neutral: read an existing transaction-current row, apply the supplied domain transform, and atomically persist the matching task/outbox update. includingTaskGraph is false for these child mutations, so they read only the current parent and its queue context. The repository implementation remains byte-identical to the reviewed and tested 1a6ad83 implementation.

Add allocates one new child ID before entering the retryable transform and appends that child to the current list. Toggle and delete find the requested stable child ID in the current list. A removed parent or removed addressed child is a no-op without a timestamp update, queued write or callback. Existing append and toggle behavior, queue generation binding, successful mutation callback, Noop queue and inherited bounded contention policy remain in use. This patch does not add new field-limit policy.

The original native Hanlin add_subtask and toggle_subtask routes call these Store methods. No Hanlin host, SDK, UI, moveSubtask/reorder, schema, queue repository, reminder scheduler, package manifest, dependency lock or general upsert code changed.

## Native RED then GREEN

Mac2's existing reserved directory was used: /Users/m1/builds/gsd-dependency-ffe07f-20261204. The 06:44:42 UTC live resource check found no Swift/Xcode/XCTest process, 102,318,960 KiB available and the prior owned run already terminated. All data was synthetic, using real GRDB repositories/outbox and disposable databases.

RED — job_7edd61442ab5, finished 06:45:26 UTC, actual swift exit 1. Four test functions exercised 17 parameter cases; every case failed, with 44 recorded issues. Same-store and shared-writer races acknowledged both actions but lost one change. Separate-pool cases additionally preserved actual SQLite error 5 failures. No test-client retry was used.

GREEN — job_984db63a3e75, finished 06:46:38 UTC, actual swift exit 0. Ten test functions / 23 parameter cases in two suites passed. These are the same 17 new cases plus three original subtask and three original dependency tests affected by the private helper rename. Build plus execution took 13.380 seconds; the test run took 0.218 seconds.

| Coverage | Cases |
| --- | --- |
| Add/toggle/delete preserve current Hebrew title, notes, exact rich bytes, completion, saved state, dependencies and siblings | 3 |
| Add/toggle/delete do not resurrect a deleted parent | 3 |
| Toggle/delete of an already removed child are no-ops | 2 |
| Concurrent disjoint add/toggle/delete in one Store, two Stores with one writer, and two separate pools on one SQLite file | 9 |
| Original happy-path subtask and dependency tests, including original Noop queue | 6 |

All nine concurrent GREEN cases acknowledge both actions, preserve both changes, queue exactly two updates and issue two callbacks. Each added child consumes one ID. Client retry remains absent. No additional dependency contention/soak/UI suite was replayed.

## Exact provenance

The original commands, source hashes, timings and exit codes are recorded in the red/green start and result JSON files. Transfer manifests record the exact changed file bytes. The original native logs are gzip-compressed without editing, including pre-existing unrelated compiler warnings.

- TaskStore.swift before: 042f7f66f661b8371d3036b810e7726a32a0ee3a0c453808aa78667821c8c2ba.
- TaskStore.swift corrected: 585b2fc23798e7325691e96a1d9c71bca3ea37baafde71d6433829e0bb73b67b.
- Unchanged TaskRepository.swift: 359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a.
- New test source, identical RED/GREEN: e6870430db1497a46bd75e61c1acc16a855fc671ffdb0e61f5efabfb3176eb42.
- Raw RED log SHA256: 4eb8d2529c7ca1206a4742d3fbae610b041d9852bf379a4d98a858ec43e39b79.
- Raw GREEN log SHA256: 8a2355e8db2f633e63156d62b3269f614a2dd142878207a3a9ed0c7c3132f18d.

This is scoped native core acceptance. Physical windows, iPhone/iPad interaction, native rich-editor gates, signing/archive and TestFlight remain separate owner scopes and are not claimed by this result.

## Independent source review

auth_mcp reviewed the exact corrected TaskStore hash and new test source, and found no blocking defect. The review verified current parent preservation, stable child lookup, removed-row/child no-op behavior, one child ID per retryable action, unchanged dependency behavior, and the unchanged repository contract. Its prior production constructor audit for the same atomic writer/outbox seam still applies. The reviewer made no edits or native reruns.
