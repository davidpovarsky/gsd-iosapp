# Existing collection limits at the atomic write boundary — 2026-12-04

Owner: gsd_product, conversation conv-ffe07ff435bd42b8822960d4fe2aed3c.
Base: 5c68955c07a8fb0812ca8132a1dc9ee4d58a4999.
Branch: fix/gsd-collection-limits-20261204.

## Verified shipped gap and correction

The original FieldLimits define at most 50 subtasks, at most 50 dependencies, and 1–100 Swift Characters in a subtask title. TaskValidator enforces those values during Save. TaskEditor also applies its own local count checks and trims/truncates child input. Native and remote Hanlin schemas already validate child title length; they do not know the current persisted list count. Hanlin tools call Store.addSubtask/addDependency, and the original visual workspace calls Store.addDependency through GSDTaskWorkspaceMutations. Those two Store actions previously omitted the authoritative count checks.

The product correction is seven added lines in TaskStore.swift. addSubtask checks the current subtask count and the supplied child title count using the existing constants and localized ValidationError cases. addDependency checks the current dependency count after the original graph validation and duplicate-edge no-op check. All checks execute inside the existing atomic transaction, before writing the task or queue. A missing parent returns before validation.

This adds no new limit and does not trim, normalize or truncate Store input. Swift Character counting preserves combined Hebrew marks and complex emoji. The repository, Validation.swift, SDK, Hanlin host/catalog, visual workspace, UI, schema and general Save behavior are unchanged.

## Original native RED/GREEN

The reserved Mac2 directory was /Users/m1/builds/gsd-dependency-ffe07f-20261204. At 06:53:44 UTC its live check found no native build/test process and 101,693,308 KiB available. The previous owned job had terminated. Tests use actual original GRDB repositories, matching outbox writers and synthetic disposable data.

RED: job_b487e7c2f4d0, finished 06:54:01 UTC, actual swift exit 1. Eight test functions exercised 21 cases: 10 failed and 11 passed, with 52 recorded issues. All six competing-writer cases started with 49 entries and incorrectly committed 51, with both calls succeeding. Full-list and invalid direct Store title additions also mutated rows and queued writes.

GREEN: job_9ccc3ab99ad3, finished 06:55:00 UTC, actual swift exit 0. All eight test functions / 21 cases passed. Build plus execution took 6.231 seconds; the test run took 0.197 seconds. The same test bytes and commands were used.

| Focused coverage | Cases | Corrected outcome |
| --- | --- | --- |
| Database already full while caller's snapshot has room | 2 | Existing typed limit error; row/outbox/callback unchanged |
| Caller snapshot full while database has one free slot | 2 | Current row accepts the addition and retains rich bytes |
| Two additions competing for slot 50: subtasks/dependencies in one Store, two Stores/one writer, separate SQLite pools | 6 | One success, one typed limit error; exactly 50 entries, one outbox item and one callback |
| Duplicate dependency at the limit | 1 | Existing no-op retained |
| Self-reference, missing prerequisite and cycle at the limit | 3 | Original graph error retains priority |
| Empty and 101-grapheme direct Store title | 2 | Original subtaskTitleLength; no row/outbox/callback mutation |
| 100 combined Hebrew graphemes, 100 complex emoji, and existing surrounding whitespace | 3 | Original title bytes stored exactly |
| Removed parent with otherwise invalid input | 2 | Existing no-op retained |

There are no test-client retries. Previously accepted core, retry, UI and soak gates were not replayed.

## Provenance and independent review

Start/result JSON files record exact commands, source hashes, timings and exit codes. Transfer manifests record source deltas. Raw native logs are gzip-compressed without editing.

- TaskStore.swift before: 585b2fc23798e7325691e96a1d9c71bca3ea37baafde71d6433829e0bb73b67b.
- TaskStore.swift corrected: f336be2bc146511efcdb628a58b61754457b8d015e544ae121d3ea23778e6a93.
- Unchanged repository: 359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a.
- Test source unchanged RED/GREEN: 1e337d2256fc3a89caefb601f5ab63de0928fdd5e8ca9002feb934abfe3ef42a.
- Raw RED log SHA256: e8863ffd5cd460dc6c4c71820c87428950acc5840e338b3b4b542b260eccd8e5.
- Raw GREEN log SHA256: 65a561d086865b7771fba52edfcf0cc5f3b806bb235995ed58c9bd1b5288b707.

auth_mcp independently reviewed the exact seven-line source delta, original limits, transaction placement, existing error/no-op ordering and new tests. No blocking defect was found. The reviewer did not edit code or rerun native tests.

One evidence-copy tool call returned an internal tool error. A read confirmed that no receipt files had been written; the bounded repeat copied and rehashed the retained original Mac logs successfully. No test was rerun for that transfer failure.

These are scoped native core results, not physical app UI, iPhone/iPad, archive or TestFlight acceptance.
