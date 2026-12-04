# GSD MCP bulk tag result limit — 2026-12-04

## Delivered behavior

`bulk_add_tags` now checks the size of each task's resulting tag union against the original limit of 20 before issuing its PATCH. An over-limit task contributes a normal per-row failure; later task IDs in the same request continue through the original loop. Its persisted task, rich content, history, and timestamp remain unchanged.

The check runs after the existing case-sensitive JavaScript `Set` union. The original order and duplicate consolidation are unchanged. Adding only existing tags, or an empty tag array, to a valid 20-tag row retains the previous timestamped write. A legacy duplicated array is evaluated after the same original consolidation.

The original incoming-array limit of 20, owner lookup, missing/foreign task behavior, version CAS, batch ordering, audit, and request ledger remain unchanged. Partial and all-failed batches still return their structured result with MCP `isError: true`, and the ledger stores a **completed** receipt for that handled result. Replaying that request returns the same original result without another PocketBase call.

## Original authority and narrow change

Base: `09fc08e9a41673949bad41ffbcbafa2c57cb2f60`.

- `GSDKit/Sources/GSDModel/Validation.swift`: existing `FieldLimits.maxTags = 20` and task validation.
- `GSDKit/Sources/GSDStore/TaskStore.swift`: original `bulkAddTags` reaches normal task validation through `save`.
- `GSDKit/Tests/GSDStoreTests/TaskStoreBulkTests.swift`: original `bulkAddTagsSkipsTaskThatWouldExceedTagLimit` preserves a full task and processes an eligible task.
- `cloud/gateway/tool-catalog.json`: incoming tag array already limited to 20.
- Original `server.mjs` checked the request array but did not check the resulting stored union.

One production block changes: the former single-line `bulk_add_tags` assignment now has a count guard inside its existing per-row `try/catch`. The guard does not throw outside the batch and does not change ledger failure classification. Exact reversal recovers the original server bytes.

| Source | SHA-256 |
| --- | --- |
| Original server | `98a991a29108dc42bd75dd5c1dd9b6157e0ab32cf7f4cf3a6d1f72d6ec8c0b2b` |
| Candidate server | `a972e5afbc68eeb75f791ed734964285ce6b3f487a0c4ec0ca76af0bf43b4651` |
| Final focused fixture | `69120c51b8703458695560641af7538d191dc585d530866a86b8cc5c0a2c1c61` |
| Nine original authorities receipt | `b63dc0430c0f05bcaf1c77e62e877d5c34583c514006987898e9e5394f560152` |
| Exact product edit proof | `0a42ba948fe5b9603c295c6ef9a464d72d6f93cbc17052883bb2119846f4ab4a` |

## Actual focused verification

All runtime checks use the original HTTP gateway, OAuth flow, tool dispatch, and request ledger against explicitly synthetic, owner-isolated PocketBase storage. No production account, database, or server participates.

| Evidence phase | Observed result | Raw log SHA-256 |
| --- | --- | --- |
| Initial original run | 13 functions: 7 failed, 6 passed; two first failures were a fixture oracle error | `772ac04a6ff8fa67a49d697595e4ad2205a900561e5b9bdd2487f4bae04ea8df` |
| Corrected original RED | 13 functions: 6 failed, 7 passed, zero skips | `2b7ffd0c6fa0fdedeb3122572c4feb463360928326371893aafa72094c7b0750` |
| Candidate GREEN, unchanged corrected fixture | 13 passed, zero failures or skips | `8aa8320e87140aa63a6d8cc8ce977f749aa9f13bc49d33ad0f619f1b1f65cead` |
| Exactly two original affected functions | 2 passed, zero failures or skips | `092f3d9b1441663d97c9c2ded3369767c1198f432581052eb6bec7af2ee59c57` |

The initial fixture incorrectly required `isError: false` for every bulk response. Original server dispatch deliberately uses `Boolean(result.failures?.length)`, while the ledger completes the returned result. Only the bulk parser was corrected to that original contract; the create-task seed parser and every outcome, data, CAS, and receipt assertion stayed unchanged. The old fixture, raw first run, exact parser diff, and correction receipt remain preserved. This first run is not counted as seven product defects.

The clean original run demonstrates six missing-cap failures: existing counts 20 and 21, a 19-tag task plus two new tags, a mixed batch, the initial partial result used for replay, and an all-failed batch. Its seven controls already pass, including the existing CAS conflict behavior.

The final 13 functions cover:

- Over-limit refusal before PATCH, unchanged full rows and exact rich/history content.
- Mixed full, missing, foreign, eligible, and later IDs with original ordered results.
- 19 to 20 success, completed task metadata, supplementary characters, Hebrew, and decomposed accent bytes.
- Duplicate and empty incoming tags at 20, legacy duplicate consolidation, and original case-sensitive distinctions.
- Empty batches, completed receipt replay, and replay after a later count change.
- Two concurrent last-slot additions through the original gateway: four actual synthetic GET snapshots contain 19 tags; one version-CAS PATCH succeeds, one conflicts, and both handled batch receipts complete.
- Incoming array count 20 accepted and 21 rejected by the original schema before storage or request effects.

The two affected original functions are:

1. `Valid supplementary text: bulk tag uses its original scalar limit`.
2. `Identifiers, dates, rich arguments, enum strings and collection bounds retain their existing checks`.

Every phase binds all 22 gateway source/test/data files before and after execution. The corrected RED and GREEN fixtures are byte-identical; only the server guard changes. Supervisors and their owned child sessions are terminal without cleanup signals.

Independent source review: `gsd-bulk-tag-a972e5af-source-review.json`, SHA-256 `9f09b4b989a12eace9970d9d758bffb5aacae020864a21f271c4af8cc4e16312`. The reviewer read the whole fixture, native authority, original wrapper/ledger, and exact reversible product span without rerunning tests.

## Scope and remaining limits

The CAS observation proves gateway behavior over the explicitly synthetic PocketBase CAS seam. It is not production PocketBase, multi-process storage, or general concurrency acceptance.

The gateway's existing case-sensitive `Set` differs from native tag canonicalization. This change preserves that behavior and does not claim complete native normalization parity or repair arbitrary malformed legacy records. A preexisting over-cap distinct tag set is refused rather than silently truncated.

No native engine, serializer, UI, SDK, schema, retry, global timeout, production deployment, or TestFlight build changed. Earlier Saved contention, asynchronous reminder ordering, native acceptance, and release work remain separate.

Full immutable operational evidence resides at:

`/mnt/development/projects/evidence/gsd-mcp-bulk-tag-limit-ffe07f-20261204`

It includes allocation and original authorities, both original runs, the fixture-only correction, product reversal proof, candidate and affected receipts, source bindings, process closure, `verification.json`, and the final commit seal.
