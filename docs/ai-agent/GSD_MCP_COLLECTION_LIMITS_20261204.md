# GSD MCP: original subtask and dependency caps

## Scope and result

The gateway now applies the original GSDModel limits when adding a subtask or a
new distinct dependency: 50 subtasks and 50 dependencies. The production change is
three added lines in the two existing handlers in `cloud/gateway/server.mjs`.
Base: `5f4a43ea7dee38ba0b794163cbc514fe5102db1e`.

The unchanged native authority is `GSDKit/Sources/GSDModel/Validation.swift`
(`FieldLimits.maxSubtasks` and `FieldLimits.maxDependencies`, both 50).
The current original Store commands already apply these limits. Full editor and
import validation also uses the original validator. The gateway previously
appended without checking these cardinalities, allowing its accepted writes to
produce rows outside that domain contract. No new native sync rejection is claimed
from this HTTP test.

The corrected original-source HTTP gate had six failing tests and ten passing
controls. The identical fixture passes all 16 tests on the candidate.
Four selected existing tests also pass: request-ID account/tool/argument binding,
subtask toggle/delete replay, supplementary subtask-title boundaries, and the
original ASCII/type boundary function. Other suites were not rerun.

## Behavior

For `add_subtask`, the existing current-row lookup and array/fallback conversion
stay in place. A full array is refused before generating a child identity or
calling `updateRow`. Valid additions retain existing child IDs and order.

For `add_dependency`, account membership and original cycle detection still run
first. Only a new distinct edge is refused when the existing Set is full. The
original duplicate-edge behavior, including its write and timestamp, remains
supported both at the cap and for a legacy over-cap row. Dependency removal is
unchanged.

The existing Set normalization remains authoritative for this gateway operation.
A legacy array with repeated IDs but only 49 distinct dependencies can still add
one new edge and normalize to 50 entries. This patch does not truncate or repair
an already invalid legacy row, and it does not introduce general payload validation.

The original messages are:

- `A task can have at most 50 subtasks.`
- `A task can depend on at most 50 tasks.`

Both new errors are known refusals before the task-storage PATCH. They carry the
existing internal `http: 400` error classification so the original request ledger
records a definitive failed receipt. The public MCP transport remains its original
HTTP 200 tool-error envelope; no global error classification changes.

Intent and failure audit/receipt records are intentionally persisted. The
refusal preserves the task and other account rows and makes no PATCH attempt;
it is not a zero-ledger-write claim. Identical retries replay the failed result
without another task-storage read or write. If task state later changes, a new
logical request ID can attempt the operation again while the old ID still replays
its original outcome.

## Original storage concurrency boundary

The gateway still uses its existing expected-version CAS endpoint. The focused
concurrency tests admit two real HTTP requests, first capturing both initial list
responses and then both current-row lookup responses at 49 entries. The responses
contain actual cloned snapshots from the synthetic account store.

The original CAS then permits exactly one stored 50th addition. The other request
receives the existing Conflict result, and both receipts replay without another
storage call. All prior members and unrelated fields remain intact.

These are gateway integration tests over an explicitly synthetic PocketBase
fixture that implements the original account/version contract. They are not
production PocketBase, Oracle load, multiprocess backend, general graph-race, or
cross-row cycle-concurrency acceptance.

## Actual verification

The test runs use the real original local gateway, its ordinary OAuth flow,
actual HTTP, and synthetic accounts only. The fixture has bounded owned-server
and read-barrier cleanup, and the runner binds the gateway source before and after
each run, reaps its own Node child, and treats cleanup signals as gate failures.
It adds no client retry or product timeout.

| Phase | Actual result | Meaning |
|---|---|---|
| RED1 | 16 setup failures, zero target-handler cases | A synthetic description differed from its rich-text fallback. Original rich validation correctly refused setup. |
| Corrected original RED2 | 6 failed / 10 passed / 0 skipped | Four current-count 50/51 cases were wrongly admitted; two later receipt scenarios failed at the same missing guard. These are two missing guards, not six distinct bugs. |
| Candidate GREEN1 | 16 passed / 0 failed / 0 skipped | Exact corrected RED2 fixture, unchanged assertions and barrier. |
| Affected original selection | 4 passed / 0 failed / 0 skipped | Two original receipt cases and two original scalar-validation cases that exercise the changed add-subtask path. |

The fixture-only correction changed the seeded description to equal its existing
`rich_plain_text`. It did not relax the rich validator or change the count,
receipt, concurrency, or preservation assertions. Both original source and raw
setup-failure log remain retained.

The 16 cases cover current counts 50 and 51, valid 49-to-50 additions, full current
row and rich-byte preservation, child identities, duplicate and legacy Set
behavior, original missing/self/indirect-cycle error priority, dependency removal,
foreign-account isolation, concurrent last-slot additions, definitive receipt
replay after state changes, and the existing non-array fallback.

GREEN1 completed at 2026-12-04 15:37:31 UTC with exit 0. The affected four completed at 15:46:07 UTC. Both gates used Node v24.22.0 at
`/usr/local/bin/node`. All 20 gateway
source/data/test bindings were unchanged during the run. The child was reaped
without a cleanup signal and both the supervisor and child were absent afterward.

## Source and evidence

Evidence root:
`/mnt/development/projects/evidence/gsd-mcp-collection-limits-ffe07f-20261204`.

| Item | SHA-256 |
|---|---|
| Original gateway | `4e1675df3d0d81081a4cd0bd7d7a1cb9a728d88920f7c6dc2b680ca51944fc8d` |
| Candidate gateway | `323c65834f7af6ead6cacbb9c871752ed1b74a8af0dac100baeacae54dc8dc53` |
| Corrected fixture, unchanged RED2 to GREEN1 | `087d3953c7a340d5e294427f301b9c9bc81fdff85e339be92d9bf150074d39b9` |
| Original native Validation authority | `6cea8df1881976c5d7068094fc087cfafb2b7cc668e6a806f8fa41c01a807623` |
| Raw setup-only RED1 | `3004a824974cf8d1c26e42e82014d29bbfe67264f5f30f1807599595a476a1e9` |
| Raw corrected original RED2 | `5a2eef20265e45640979d56381c72fe8be88fec3947086628b3036b7ff7f9d40` |
| Raw candidate GREEN1 | `f4a24952fd483ab690424b358ea34162c79f0ff7451943b5d8ae3daccaa54b37` |
| Raw four affected original cases | `0bed6b8221c2be024f91de68d463c7322ed8cd36edeec9dd9d8e4f3e06c4205e` |

`product-edit-proof.json` reverses the two exact insertion spans to the original
gateway bytes and records the coordinator's bounded execution assistance.
`fixture-correction.json` retains the one-field setup correction.
`red2-classification.json`, the original gate receipts, and the final
`verification.json` / `sealed-receipt.json` retain the source and runtime bindings.

Independent source review covers both the corrected fixture and the three-line
product diff. Final sealed-commit review is recorded separately by the coordinator.
The earlier valid-text scalar fix remains unchanged. No malformed-Unicode operation,
SDK change, new rendering engine, server clone, production deployment, native
build, UI test, or TestFlight action is part of this scope.
