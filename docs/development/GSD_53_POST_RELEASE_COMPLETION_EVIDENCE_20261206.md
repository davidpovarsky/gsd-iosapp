# GSD Tasks 4.1.0 (Build 53) — Post-Release Completion Evidence (2026-12-06)

- **Asana Project:** `1220770501963372` / **Root Task:** `1221195616814551` (recorded in GitHub for Asana sync; Asana MCP unavailable in this session)
- **Development Heartbeat Run:** `agy-lorvex-173-final-cont-83158997`
- **Repository / Branch:** `davidpovarsky/gsd-iosapp` — `fix/gsd-post52-sync-store-20261206` (ready for owner-approved merge to `main`; not merged or force-pushed)
- **Product Source Commits:**
  - Fix commit: `9ed40d4290c0bf9cc51bc54c1b1932628ee18739`
  - Build bump (`4.1.0 (52) -> 4.1.0 (53)`): `b75fa30e23e31c7971514e29325736619591e7b2`

## 1. Root Causes & Fixes Verified

1. **Real Product Concurrency & Determinism Bug in `GSDKit/Sources/GSDStore/GSDJSON.swift`:**
   - `GSDJSON.encoder` and `GSDJSON.decoder` were shared mutable `static let` reference instances used concurrently across `@MainActor` and GRDB writer threads, and `encoder` omitted `.sortedKeys`. Under parallel execution (`TaskDatasetAtomicityTests.legacyNullTimerBackupRetainsTheOriginalDecoderResultInAllStores`), back-to-back encodings of identical `timeEntries` produced non-deterministic bytes.
   - **Fix:** Converted `GSDJSON.encoder` and `GSDJSON.decoder` to per-call computed instances with `encoder.outputFormatting = [.sortedKeys]`.
   - **Regression Added:** `GSDKit/Tests/GSDStoreTests/GSDJSONConcurrencyTests.swift` (64 concurrent tasks × 50 encode/decode iterations verifying key order and exact byte identity).
2. **All 4 `GSDSyncTests` Failures Resolved (547/547 PASS):**
   - `SyncEnginePushIdentityTests` (2 failures) & `ResurrectOnSightTests` (1 failure): `SyncEngine.push` invokes `prepareUnreadContent` -> `GET /api/collections/tasks/records/<recordId>` to protect cloud `rich_content`/`planned_date` when unread locally. Test stubs (`Executor`, `FakeServer`) lacked single-record `GET` routing and returned collection list JSON (`DecodingError`). Added faithful single-record `GET` routing + added regression `refusedUnreadFetchEndsPush` (401/403).
   - `SyncEnginePushTests` M1 (`.unsupportedQueue`): `ArchiveRepository.archiveLiveTaskAndEnqueue` strictly requires `GRDBSyncQueueRepository` for atomic SQLite transactions. Passed `syncQueue: base` to `TaskStore` while keeping `queue: ArchiveOnFirstSeedWrite(base)` in `SyncEngine`.
3. **Parallel `GSDStoreTests` Contention Root Cause Proven & Fixed (634/634 × 2 Full Parallel PASS):**
   - `TaskStoreDependencyBusyRetryTests` & `TaskStoreTimerMutationTests`: lock holder ran `DispatchSemaphore.wait` inside Swift's cooperative pool and waited on a `@MainActor` iterator hop before calling `release.signal()`, exceeding the 2s SQLite busy-retry budget under 634 concurrent `@MainActor` tests. Moved lock holder onto a dedicated OS `DispatchQueue` and signaled `release.signal()` synchronously from GRDB `db.trace` on attempt 2 (and `operation.cancel()` before release in the cancellation test) with zero product assertion weakened.
   - `TaskStoreObservationRecoveryTests`: `TaskStore`'s 5-failure backoff sleeps `1s` per retry (5s–8s minimum even uncontended); under 634 concurrent `@MainActor` tests, 5–8 sleep-wake cycles take ~11–15s wall-clock time. Raised only `eventually(...)` polling budgets (`.seconds(30)` / `.seconds(40)` / `.seconds(10)`); all product assertions and settling intervals unchanged.

## 2. Verification Summary (0 Failures)

- `GSDKit` full **parallel** `swift test` — **2 consecutive passes, 0 failures:**
  - `GSDModelTests`: **43/43**
  - `GSDSyncTests`: **547/547** (including `refusedUnreadFetchEndsPush`)
  - `GSDStoreTests`: **634/634** (including `GSDJSONConcurrencyTests`)
  - `GSDCloudTests` / target 4: **174/174**
  - `GSDCoreTests`: **406/406**
  - **Total:** **1,804/1,804 × 2 PASS**
- `Packages/GSDHanlinAgent` `swift test`: **85/85 PASS** (36 XCTest + 49 Swift Testing)
- `cloud/gateway/*.test.mjs`: **113/113 PASS** (86/86 PocketBase cloud acceptance already verified on server)
- `Packages/GSDHanlinAgent/Acceptance/ChatGPTAccountState/run.py`: **13/13 PASS** (unchanged closure)

## 3. Build 53 TestFlight Delivery, Catalyst & Encrypted Archive Receipts

- **Version / Build:** `4.1.0 (53)`
- **Signed IPA:** `GSD.ipa` (`50,796,057` bytes, SHA-256 `cfc5da6e8e9790501ac21e8cb74bcaa3c346446869f314b773eda686862900cd`)
- **Bundle Audit (`scripts/verify_gsd_release_bundle.py`):** `GSD_BUNDLE_AUDIT_PASS 5 signed=True` (5/5 targets Build 53, `NA6HPWARQ2`), 9/9 Hanlin OpenUI assets exact byte match
- **Mac Catalyst Release Build:** `** BUILD SUCCEEDED **` (`RC=0`)
- **Apple Validation (`xcrun altool --validate-app`):** `RC=0` (0 errors)
- **App Store Connect Upload (`xcrun altool --upload-app`):** `RC=0`, Delivery UUID / Apple Build ID: `43dea420-b04b-40f0-8668-b9442f635839`
- **App Store Connect Readback:** `processingState: VALID`, `internalBuildState: IN_BETA_TESTING`, `betaGroup: GSD Owner Testing` (`791ccd13-9b19-46c4-b1c6-380887f27edb`, `ATTACH GROUP RC=204`, `confirmedInGroup: true`)
- **Encrypted IPA Archive:** `dev_archive_crypt:IPA/GSD/b75fa30-53/GSD.ipa` (`VERIFIED_OFFLOAD_OK` + `VERIFIED_RESTORE_OK`)

## 4. Owner-Gated Items Remaining

- **Personal ChatGPT Account Live Sign-In & Model Execution** (`1220820292511448`, `1220828170452113`, `1220773422959000`, `1220772596801628`): intentionally NOT marked complete; requires owner's interactive sign-in & live model response on physical TestFlight device.
- **Branch Merge to `main`:** `fix/gsd-post52-sync-store-20261206` is clean and pushed for owner approval; not merged to `main`.
