# Planned-date presence across Wire and Sync

## Status and scope

This change carries the existing model's three planning states through task wire records and the original synchronization paths. All 23 Wire, Sync, and affected rich-content functions passed, covering 50 cases on the composed native source. The shared run's two separate local-test failures and targeted correction are retained explicitly below.

The five product files are `PocketBaseTaskRecord.swift`, `TaskWireMapper.swift`, `SyncBackfill.swift`, `SyncEngine.swift`, and `SyncCursor.swift`. Two focused test files, this document, and five current-contract oracle sites in `RichContentBackfillTests.swift` complete the nine-path scope. Model and repository changes belong to the separately reviewed local-preservation phase; server schema and producer changes belong to the separate server phase.

The model already distinguishes a date that was never read from an explicit clear. The old wire record omitted that distinction: it ignored `planned_date`, rebuilt tasks without planning, and omitted represented planning from outgoing records. A legacy task imported after an earlier sync could also bypass the original body repair because its rich content was already known.

## Wire contract

| Incoming field | Model state | Outgoing field |
| --- | --- | --- |
| Key absent | Unread; preserve a known value or clear from the current local task | Omitted when unread |
| JSON `null` | Known clear | Empty string |
| Empty string | Known clear | Empty string |
| Valid nonempty date string | Known date | Original `WireDate` format |
| Invalid nonempty string or wrong JSON type | Existing typed decoding refusal | No write from that refused body |

The decoder uses the original `WireDate.parse` and the phase-one `TaskExport.isRepresentablePlannedDate` guard. The local-preservation phase exposes that same guard at package scope without changing its body. No second date parser, normalization policy, or planning horizon is introduced. Existing record fields decode first, retaining their error precedence. The synthesized encoder omits an unread optional field.

An accepted incoming record with represented planning supplies that intent. An absent field retains the current task's represented planning. The queued-payload mapper takes planning from the current row: a missing or unread current row leaves the key off the patch, while a current clear emits an empty string. It does not recover planning from a stale queued payload.

## Existing repair and conflict handling

The sync cursor advances from contract 5 to 6 through the original one-time full-pull mechanism. The upgrade can therefore repair a same-version task that an older build read without planning. A later legacy import remains distinguishable through the model's unread state, even after the cursor is current.

The existing authenticated body lookup is reused for unread planning. Its account, record identity, task identity, and exact listed-version checks are unchanged. An observed body is reused only through the original cache. The existing compare-and-swap repair rereads the row after interference, so a clear acknowledged during the body read survives the subsequent push. Retry limits, timestamps, reminder resolution, last-write-wins decisions, session fences, and queue handling are unchanged.

Rich-content conflict detection still runs before planning repair. A rich conflict remains a thrown `RichContentBackfillConflict`. A mismatched account remains a thrown `SyncIdentityMismatch`, without consuming a queued retry. A malformed date received through the original client becomes `PocketBaseError.decoding` and follows that existing failed-attempt policy. A changed listed version remains a quiet deferral.

## Archive, trash, and restore

Unread planning uses the same body-repair admission points as unread rich content before a late queued deletion, library publication, or restore. The local phase supplies:

```swift
backfillPlannedDate(
    _ value: Date?,
    expected: CloudLibraryChange,
    owner: String
) async throws -> CloudLibraryChange?
```

Calling this API represents intent, including a nil clear. It verifies the captured metadata and current row, updates the planning columns in its original database transaction, and returns the storage-normalized snapshot. A refusal returns nil.

The engine first performs the original rich repair. It then passes that returned snapshot to planned-date repair, retaining the exact version and pending-state checks. These are two separately guarded repository calls: a rich repair can commit before a subsequent planning repair refuses. This change does not introduce an all-fields atomic transaction. A refused repair prevents that captured library payload from being published.

The original library decoder and millisecond encoder remain authoritative. Retained field values, including opaque rich content, are preserved; arbitrary outer JSON formatting is not promised after the original encoder runs.

## Evidence and focused verification

The original package was compiled once with both owners' frozen fixtures. The Wire/Sync selection then ran separately with the existing compiled products and unchanged production source at `8feda5f39f87fd705e81e32ac9bd8984dd846108`.

The original run selected 19 functions and 44 cases. All eight Wire functions and ten Sync functions reported failure; the absent-remote-field control explicitly passed. The original raw log and result remain immutable. Parameterized cases without individual terminal output are not relabeled as individually reported passes.

One original failure was a new fixture's incorrect expectation: it expected a returned failed count where the original API correctly threw a rich-content conflict. That assertion now catches the exact original type and retains every state and queue check. The new wrong-owner scenario was also corrected, from an anticipated failed-count response to the original identity-error throw and zero retry charge. The exact inverse diff is retained. No original full selection was repeated for these source-grounded corrections.

The candidate selection consists of:

- The same 19 new functions and 44 cases, with those two error-oracle corrections.
- Four directly affected existing rich-content functions, totaling six cases.
- The local owner's separately frozen 37 functions and 99 cases in the one combined candidate gate.

The actual shared run used 388 bound inputs and reported 147 passing cases out of 149. All 50 cases in this Wire/Sync scope passed. The two failures were newly added local archive/trash checks that compared a stored Date with its decoded millisecond-JSON value using exact floating-point equality. A separate diagnostic preserved the failing assertions and showed a one-ULP difference while the complete payload matched the original encoder exactly. The local owner corrected only that new test oracle, retaining exact payload and nonplanning comparisons and the original less-than-one-millisecond bound; its two targeted cases then passed. No product code or Wire/Sync fixture changed after the shared run. The final coverage is 147 prior passes plus two targeted passes, not a fresh 149-case pass.

The existing rich-content oracle changes refer to the current cursor contract instead of hardcoding 5. Explicit legacy-4 and legacy-5 controls and the new 5-to-6 upgrade case remain. This is a source-known adjustment; no original runtime failure is claimed for it. The whole rich-content file and earlier broad suites are not replayed.

Evidence is retained as `original-red-classification.json`, `error-oracle-correction.json`, `rich-oracle-proposal.json`, `rich-oracle-applied.json`, `product-edit-proof.json`, and `candidate-selection.json`. Independent source reviews bind the five product files, the required local dependencies, and the original Wire fixture. `candidate-native-scope-result.json` binds the 23 exact passing functions, 50 cases, original raw log, closed process session, and all 388 composed source inputs. `local-targeted-composition-addendum.json` binds the separately corrected local two-case result and proves that every production file and all eight compiled files in this scope stayed unchanged.

## Compatibility and remaining boundaries

Older clients may omit the field. An upgraded client preserves represented current planning when handling such an update. That does not recover information that an entirely old client never stored before creating or restoring a new row. Authoritative whole-dataset replacement retains its original reset semantics.

An old server that never returns the field leaves it unread; an eligible legacy row may require another authenticated body lookup on a later sync attempt. This scope adds no cache lifetime or performance claim.

The Wire and Sync changes require composition with the local package validator and guarded library API. End-to-end server acceptance also requires the separately qualified optional DateField and producer behavior. No production deployment, UI planning control, or general release acceptance follows from this phase alone.
