# GSD MCP bulk tag canonicalization — 14 December 2026

## Scope and authority

This is a bounded repair of the existing bulk_add_tags behavior. The original GSD specification requires lowercase tags. TaskStore.canonicalTags and saveCurrentBulkTask apply lowercase and Swift String equality before per-task validation. The gateway's case-sensitive Set can add duplicate spellings or reject an otherwise valid twentieth tag.

Base: cf8b3270ed8319e0c4f1b483a60254040b7e2bbf.
Owner: Shachar / agent-fb2913a81c954098be12b1ee0a4ca275.
Isolated branch: fix/gsd-mcp-tag-canonicalization-shachar-c82b4f9b.

## Verification plan

- Add HTTP cases through the existing gateway/OAuth and synthetic PocketBase fixture, before editing product code.
- Preserve the original max20 guard, partial batch behavior, CAS, request receipts and replay assertions.
- Check first-occurrence order, exact UTF-8 of the first lowercase representation, canonical-equivalent Unicode, and distinct strings such as straße/STRASSE.
- Read-only calls retain remote spellings and never rewrite data.
- Qualify Unicode expectations with the exact original Swift function.
- One existing characterization explicitly retains the old gateway's case-sensitive behavior. Once the new scope is qualified, update that expectation to the original native contract and preserve its inputs, byte comparisons and data-integrity assertions. Retain the original RED log.
- Review, commit, push and merge only after focused tests and peer review, then verify the merged source.

## Boundaries

Only bulk_add_tags changes in this wave. No data migration, sync-pull normalization, cross-account changes, dependency changes, production deployment, Apple build or TestFlight acceptance is implied.

## Resuming from here

The product fix and focused regression are complete. Yuval independently reviewed the entire product delta, tests, thirteen native oracle cases and the original TaskStore authority: CLEAR. Normal development PR merge and post-merge verification are the next steps.


## Implemented behavior

Only the bulk_add_tags write branch changes. It lowercases Unicode scalars, compares NFC keys to match canonical-equivalent native strings, and keeps the bytes and order of the first lowercase spelling. The final maximum of 20 remains after deduplication. It refuses malformed stored tag values before a PATCH instead of coercing or silently discarding them; other valid rows retain the ordinary partial-batch behavior.

The original TaskStore.canonicalTags at lines 410–416 is the authority (base above, source SHA256 0ef87f3f779bb45325050780aa7c21d11b580f8b226dc1a1c2a3ef740d142824, exact function SHA256 b6c4d668455a6262848845c1fc342b56e5da2eb1446e71bf320aada55b70ab09). Its actual Apple Swift output distinguishes ΟΣ→οσ from JavaScript whole-string lowercase ΟΣ→ος. That observation is why the gateway lowercases each scalar before the canonical comparison. This is lowercase, not full Unicode case folding: straße and strasse remain distinct.

getRow, account isolation, final-count guard, CAS/versioned PATCH, rich document bytes, receipt persistence and replay are unchanged. Reads keep remote spelling. No migration or implicit normalization of create/update/sync paths is added.

## Actual verification

| Evidence | Result | Exact log SHA256 |
| --- | --- | --- |
| New HTTP cases on unchanged product, 19:27:50–19:27:53 UTC | 18 total: 14 pass, 4 expected failures, no skips/cancellation | b60bad555d8afcea014da40d33cd73de86102b837ea357395f41dfd7850d0276 |
| Exact original Swift function, 19:32:07–19:32:22 UTC | exit 0; 13 inputs with output strings and UTF-8 arrays | 653f652f62890f43bb7b340aced6a1a332ec54c0a9dc20712cedfb779325f276 |
| Focused candidate HTTP gate, 19:43:29–19:43:33 UTC | 33/33, no skips/cancellation | 1fd3647cf30a8b907ae41dc62f9c68ee661e4bf6ec87e2839194c5c7208c7688 |
| Candidate regression, 19:44:40–19:45:00 UTC | 79/79 across five files, no skips/cancellation; includes the same 33 cases | cf384177a536000d4b6f03cb75979b4704d27e6a0335b47d0df9c29696448a00 |

The five regression files are bulk-tag-limit, collection-limits, request-receipts, rich-content and scalar-length. Node is v24.22.0; the sequential test command and unchanged-before/after source hashes are retained in the receipts. Tests use the actual gateway HTTP/OAuth code with synthetic local PocketBase storage; they are not production or live OAuth acceptance.

The existing case-sensitive characterization was deliberately realigned to the original native contract: same inputs and full-row/UTF-8 checks, new expected lowercase/canonical output. Twelve other old cases were retained. The original failing test source is retained with its independently verified original SHA256, so the RED is reproducible and not reconstructed by weakening assertions. The added thirteen native cases take expected strings and byte arrays from an actual Swift execution, rather than a JavaScript implementation of the proposed algorithm.

Raw source, input, output, failed attempt, RED/GREEN and regression receipts are in docs/testing/evidence/mcp-tag-canonicalization-20261214/. The test fixture is cloud/gateway/fixtures/native-tag-canonicalization.json.

## Native oracle limitation and failed attempt

The first wrapper invocation failed with exit 64 before Swift because the original mac-storage build wrapper invokes xcodebuild and is not a generic command runner. It is preserved under attempt01-wrapper-failure; it is not a passing test. The successful second attempt used direct original xcrun Swift, isolated cache and the already verified capacity gates. PID/group 9363 closed naturally, with no remaining owned processes. Forecast was 1 GiB, observed peak was 1,341,816,832 bytes (about 1.25 GiB); this difference is retained truthfully. Available RAM was 27,484,274,688 bytes, with conservative joined forecast 13.75 GiB, pressure 1 and zero swap.

The thirteen samples qualify the specific native interoperability risks tested, not every Unicode-version combination. This was a small exact-function oracle, not an app build, simulator run, signing check or full native tag-suite acceptance. There is no new dependency.

The raw RED TAP contains diagnostic whitespace. It is stored losslessly as red/run.tap.gz; decompression reproduces the original b60bad55… SHA256. The original uncompressed run remains in the external evidence directory. No raw log was trimmed and no whitespace check was disabled.
