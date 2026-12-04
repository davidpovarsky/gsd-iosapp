# GSD MCP: original time-entry limit

## Delivered behavior

The original `start_timer` handler now refuses to append when the current task already has 1,000 time entries. The check uses the same maximum as `FieldLimits.maxTimeEntries` and `TaskValidator`. It runs after the existing Saved and already-running checks and before generating an entry ID, reading the new-entry clock, or issuing a PATCH.

The change is one added production line. The original native engine, cloud schema, account lookup, version CAS, request ledger, stop calculation and stored history remain unchanged. No history is truncated. Existing Saved, missing-task and already-running error messages and their classification retain their original precedence.

Only the newly demonstrated pre-write limit failure is marked with internal `http:400`. The MCP transport remains its original HTTP200 tool-error response. The original request intent and failed audit/receipt are written, allowing the same failed request to be replayed without another storage call. This is not a claim of zero ledger writes.

## Source authority and allocation

Base: `ed33b1a31155e6c1b3d45480c9f1a4a8d32d24e6`.

Branch: `fix/gsd-mcp-timer-limit-20261204`.

Worktree and evidence directory suffix: `gsd-mcp-timer-limit-ffe07f-20261204`.

A fresh Asana/Heartbeat/Git check covered 34 GSD worktrees before allocation. The original native/UI/release and visual-adapter owners retained their scopes. No Mac or production job was allocated.

`original-authority.json` binds nine original files by full SHA256 and Git blob, including FieldLimits/TaskValidator, TimeTracking, TaskStore, TaskImporter, the catalog, task-domain and request-ledger. The source says:

- FieldLimits permits at most1,000 time entries; TaskValidator rejects larger arrays.
- The native TaskStore invokes original TimeTracking.start, preserving already-running priority, then enforces the same maximum.
- The gateway previously performed the Saved/running checks and appended with no maximum check.

The original server is preserved separately and the edit is reversible byte for byte. No native test claim is inferred from the HTTP gate.

## Actual original reproduction

The first original-source run executed eleven functions with no fixture or compilation failure: three failed and eight passed, with zero skips. Two capped starts at counts1,000 and1,001 were accepted. The future-replay case failed at the same initial cap assertion. These are three failing scenarios for one missing guard.

All eight compatibility controls already passed on the original source:999→1,000, empty/absent/null history, running priority, Saved priority, missing/foreign tasks, stop at1,000, stop at1,001, and the single-winner version-CAS race.

Original log SHA256:
`2aa674f04f792c1becd7ffe5508fec20f4ca9926a4a6a653b19366ca1099bbcf`.

Original classification:
`67a4238e0534622412bf469c7f4cb175f2289a9d64e899618563bf5e22194d5d`.

## Candidate and affected checks

The candidate completed at 16:06:43 UTC: **11/11 passed**, zero failures, cancellations or skips. The same frozen eleven-function fixture passed without a fixture correction.

Exactly two selected original timer-related functions then passed at 16:11:46 UTC: valid supplementary timer notes, and omitted optional text/empty-string rejection. No other original function or native gate was rerun for this change.

| Phase | Result | Raw log SHA256 |
| --- | --- | --- |
| Original RED | 3 failed, 8 passed / 11 | 2aa674f04f792c1becd7ffe5508fec20f4ca9926a4a6a653b19366ca1099bbcf |
| Candidate GREEN | 11 passed / 11 | 891c1c9ba2a526117d4e4a7b047ca093f9680854cf6674393414b596b77a7b43 |
| Selected original controls | 2 passed / 2 | 4232483e9aaafab47f5ce4fdc89429efe2fb72d4af7cc99b8928ccdd87b7aadf |

All 21 gateway source/test/configuration hashes matched before and after each run. Between original RED and candidate GREEN, only server.mjs changed. All owned supervisor/child processes and session members were checked absent; no cleanup signal was needed. Node syntax and Git diff checks passed.

The exact same test bytes are used for RED and GREEN:
`1a4b8e62ce31eb6051bda0c669ab8a411709d388c648a503b2fcbbab924605d8`.

Candidate server:
`98a991a29108dc42bd75dd5c1dd9b6157e0ab32cf7f4cf3a6d1f72d6ec8c0b2b`.

The eleven new functions verify:

| Scenario | Required behavior |
| --- | --- |
| Counts1,000 and1,001 | Refuse before PATCH, preserve full account rows and retain a replayable failed receipt. |
| Count999 | Append exactly one new ID, preserve every existing ordered entry and unrelated field/rich byte, retain completed-task behavior and replay without another write. |
| Empty/absent/null history | Preserve the original first-timer fallback. |
| Running timer below/at/above cap | Preserve original already-running refusal. |
| Saved task with and without running timer | Preserve original Saved refusal before running/count checks. |
| Missing and foreign task | Preserve original account lookup refusal without mutation. |
| Stop at counts1,000 and1,001 | Preserve count, previous entries, sum-then-floor duration, omitted/existing or supplied notes, and replay. |
| History changes after capped request | Old request keeps its sealed failure; a new request may use the available slot. |
| Two starts from count999 | Two real gateway calls read the same stored version; original synthetic CAS accepts one and reports one Conflict, preserving exactly1,000 entries and one open timer. |

The CAS fixture captures and returns actual cloned account snapshots at the original two initial list reads and two current-row reads. It does not mock the gateway result or retry the client. It models the original PocketBase version check; it does not establish multiprocess or production PocketBase concurrency.

The original injectable gateway clock is fixed only in the fixture to assert exact start/stop timestamps and durations. The product clock is unchanged. Owned fixture servers and temporary state are closed; the bounded test supervisor records child reaping and rejects any run requiring cleanup signals.

## Evidence

Private evidence:
`/mnt/development/projects/evidence/gsd-mcp-timer-limit-ffe07f-20261204`.

| Receipt | SHA256 |
| --- | --- |
| allocation.json | 9eb796fc61cd62a6968f22bdb6227b3f68c56ae3c953e28ff2bfa97cf72abea4 |
| original-authority.json | feef41bbaf19c9c53016396b2ec1e41d52cd7feaaa349b267ecb7533807793c0 |
| fixture-source.json | 4f044e3a260b679468bc5f04736fe59a117786c843b804f19c8dc95ea385be8a |
| product-edit-proof.json | 0bb15efb2d0c021d2307f7971a70a29a07c28f6d154c1e5d5c3c9cbef684ea07 |
| product.diff | dc6ddb91ad29fbaa01c0044e50e7f0abb98b089a876d651f6bdb7e0ee6dd351d |
| run-node-gate.py | 2f3239ea2a332930611259da2b4c08e7d3ba5a463fdf85f83cdae772b1a0b03c |

Final verification and the sealed receipt bind these artifacts, the original raw logs, source manifests, the three committed files and the independent source review. The final sealed peer receipt is retained separately by its reviewer; no peer test repetition is required.

## Limits and remaining acceptance

The tests use the original local gateway/OAuth flow with synthetic PocketBase HTTP storage and synthetic accounts. They do not change or qualify Oracle, personal OAuth consent, an installed app, synchronization on physical devices, UI gates or TestFlight.

Legacy histories above1,000 remain readable and stoppable under the original behavior; this patch does not repair or truncate them. Existing `endedAt` interpretation is unchanged, and malformed entry-format validation is outside scope. No native library, general validator, timeout or retry policy changes. No accepted native/soak/full gateway gate is rerun.
