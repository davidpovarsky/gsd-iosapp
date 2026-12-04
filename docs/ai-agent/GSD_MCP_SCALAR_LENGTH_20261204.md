# GSD MCP ordinary-text scalar lengths

## Problem and correction

The GSD gateway rejected valid task text before dispatching a tool. Its original JSON Schema checks used JavaScript string.length, which counts UTF-16 code units. For example, 41 ordinary supplementary emoji counted as 82 against a title limit of 80, although the original Hanlin schema validator counts them as 41 Unicode code points.

The correction adds one private length helper in cloud/gateway/server.mjs and changes the two existing scalar/array-item length sites in filterValidArgs. The helper iterates code points for the closed set title, description, query, notes and tags, stopping immediately above the original maximum. It does not allocate an array for the whole string or rewrite any text.

| Public text site | Original maximum | Public operations exercised |
| --- | ---: | --- |
| Task title | 80 | create_task, update_task |
| Task description | 600 | create_task, update_task |
| Each tag | 30 | create_task, update_task, bulk_add_tags |
| Subtask title | 100 | add_subtask |
| Timer notes | 200 | stop_timer |
| Search query | 200 | list_tasks |

The original numeric limits, minima, omission rules, enum checks, array cardinalities and type checks remain in place. Identifiers, request IDs, dates, rich-content source/fallback arguments and transport byte limits retain their existing checks. All code outside the helper insertion and two length expressions is byte-identical to the base.

## Original authority

The schema contract is Unicode code-point length. In the pinned original Hanlin SDK, booleanSchemasAndUnicodeScalarLengthsAreStandard accepts one supplementary emoji with maxLength 1 and rejects a decomposed two-scalar accented character with the same bound:

- [Pinned Hanlin schema tests](https://github.com/davidpovarsky/hanlin-ai/blob/d65bb9a3c69bd78b0ed4da7279029019ea66726a/Packages/HanlinAgentSDK/Tests/HanlinAgentCoreTests/HostSchemaValidationTests.swift)
- [Pinned Hanlin validator](https://github.com/davidpovarsky/hanlin-ai/blob/d65bb9a3c69bd78b0ed4da7279029019ea66726a/Packages/HanlinAgentSDK/Sources/HanlinAgentCore/HanlinHostSchemaValidation.swift)
- [Original native GSD tool catalog](https://github.com/davidpovarsky/gsd-iosapp/blob/8c6a64423cdc04e18aa196c2798d3773d55f1806/Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDHanlinToolCatalog.swift)
- [JSON Schema 2020-12 string model](https://json-schema.org/draft/2020-12/json-schema-core) and [length validation](https://json-schema.org/draft/2020-12/json-schema-validation)

The domain TaskValidator separately counts Swift Character values. That grapheme-level rule is unchanged. This gateway correction follows the original scalar schema contract, including decomposed accents, rather than introducing normalization or a new grapheme policy.

## Actual verification

Base: de7692b2d62f76f5c5df89080893c06e85307906, corresponding to public 8c6a64423cdc04e18aa196c2798d3773d55f1806, tree 21c93c56b9d3098c935b6542dbd346a712a57393. Runtime: Node v24.22.0 on the isolated GCP worktree.

| Gate | Source | Result |
| --- | --- | --- |
| Original public HTTP regression | Original server 8c4ea50e; frozen test b947c42e | 15 tests: 10 expected failures, 5 passing controls; 0 skips |
| Same public HTTP regression after correction | Server 4e1675df; identical test b947c42e | 15/15 passed; 0 failures, skips or cancellations |
| Existing affected MCP auth, receipt and rich-content tests | Same candidate | 19/19 passed; 0 failures, skips or cancellations |

All ten original failures were the actual public response Invalid tool or parameters for valid supplementary text. There were no fixture-only failures. The complete RED remains preserved.

The new tests use the actual original gateway over local HTTP, including its ordinary OAuth flow with synthetic accounts. PocketBase is an explicitly synthetic owner-isolated HTTP storage fixture following the pre-existing request-receipts tests. It enforces the existing expected-version comparison; no production account or Oracle server is involved.

The successful regression checks both the first previously rejected length and the exact scalar maximum at each of the ten public text sites. For the nine write sites it verifies the stored UTF-8 bytes, exactly one acknowledged write, and receipt replay without a second mutation. Existing rich-content bytes survive the relevant edits. Other checks cover ASCII minima/maxima, out-of-range and ordinary-type rejection before storage/audit/receipt, decomposed accent counting, visible Hebrew/RTL text, omitted versus empty values, the deliberately excluded argument categories, request-ID conflicts and cross-account isolation.

The three runs bind the same 19 gateway source/data/test files. Only server.mjs differs between original RED and candidate GREEN; the new fixture is identical. Each child process was reaped; the runner recorded no cleanup signal. Terminal supervisor/child absence is part of the private verification receipt.

Commands:

    node --test --test-reporter=tap --test-concurrency=1 cloud/gateway/scalar-length.test.mjs
    node --test --test-reporter=tap --test-concurrency=1 cloud/gateway/mcp-auth.test.mjs cloud/gateway/request-receipts.test.mjs cloud/gateway/rich-content.test.mjs

## Evidence binding

Complete raw logs, before/after source maps, original source/test copies, allocation/design, exact reversible product diff and terminal verification remain in:

    /mnt/development/projects/evidence/gsd-mcp-scalar-length-ffe07f-20261204

| Artifact | SHA-256 |
| --- | --- |
| Original server | 8c4ea50e1bbe8905491d1fd499f1bd44a4f669c58d6b2255f252bfa51aa9b0a8 |
| Candidate server | 4e1675df3d0d81081a4cd0bd7d7a1cb9a728d88920f7c6dc2b680ca51944fc8d |
| Frozen new test | b947c42e0449eb549471287a8fe5adad9a6fe3d1626d72f89aa6e10e53c4f81e |
| Original RED log | a6654c939cdc9845e5c62ce41bb45b5fbc0d58aa68841467d4e7ae16f5c7b403 |
| Candidate GREEN log | 7be5b57992dfe0f8fd5ea1c79d57e52c650460994b761a269e03599ec498d4fe |
| Existing affected tests log | 275c9d21c6d3e81c711e53354f62b4ac46bfc0197140d49f1e7a7d77065a2e43 |
| Original Hanlin schema test authority | 32c7d2350bc871bc87fa45d0536d81e2c631af594bff7d5f941f6f3f0e4cb327 |
| Original Hanlin validator authority | 0b8d1e3ff747b156d73a7bb67e80f95fc348ae9269f8dd3ae40a702d9da57432 |
| Exact product diff | bbc3bfb6a9f6cdcb3dee4a9f7ce2de4a47fadaa5e0bee6057b1886d362c2c4ea |

verification.json and the post-commit sealed receipt in that evidence directory bind the complete packet. The focused change and test are the reviewable Git deliverable; operational inventories are retained with the private evidence.

## Acceptance boundary

This is verified ordinary valid-text behavior in the original local gateway. Oracle rollout, device/native execution of the changed gateway contract, personal ChatGPT connection, UI acceptance and TestFlight distribution require the existing separate acceptance lanes. Malformed-Unicode handling, collection-cap guards and general schema conformance are outside this change. No performance claim is drawn from the functional test durations.
