# Planned-date preservation in local persistence

This change preserves represented planning when a legacy or unread task updates or moves an existing task. It builds on the three-state Task contract introduced in phase 1: unread, known clear, and known date. It does not change the original date codec, transaction retry policy, whole-dataset replacement policy, or UI.

## Contract

An incoming task with `hasReadPlannedDate == true` is authoritative, including a nil date that explicitly clears planning. An unread incoming task may inherit planning only from the current same-ID source listed below. The first represented source wins; a known clear stops fallback exactly as a known date does. All other incoming fields keep their original meaning.

| Entry point | Source for unread planning |
| --- | --- |
| Live upsert, conditional replacement, single-row atomic mutation | Current live row |
| Parent in atomic completion with optional successor | Current live parent; successor insertion remains unchanged |
| Explicit archive or trash move | Current live row, then existing destination row |
| Queued trash | Original current-live precedence; if that live row is unread, existing trash planning can supply the field |
| Legacy restore | Represented recovery payload wins; unread recovery may inherit the current live row |
| Ordinary resurrection | Live, then trash, then archive |
| Guarded resurrection | Existing guarded trash source, then live |
| Admitted cloud-library archive/trash apply | Live, then destination, then the other recovery table |

Lookup uses the original SQL task identity. It reads only `plannedDate` and `plannedDateKnown`, so preservation does not newly decode unrelated embedded collections. A non-null stored date is represented even when a legacy flag is false.

The explicit whole-dataset `replaceAll` operation remains an authoritative reset. An unread record supplied to that reset can remain unread. A newly created unread row with no represented current or recovery source also remains unread. This is not a promise that an old client can preserve a field it never represents when it creates an entirely new row.

## Transaction and error boundaries

The existing GRDB write boundaries, root per-file task admission, four-attempt bounded retry policy, queue capability and dataset-generation fences remain unchanged. Pre-existing row encoding and refusal order stay in place. The change resolves only the two planning fields at the existing transaction-current point.

For queued operations, the task passed to the original queue factory carries the resolved planning. Queue envelope identity, operation, timestamp, dataset generation, retries and ordering remain the original policy. Existing insert/update/delete failure behavior and rollback apply. The optional completion successor is still inserted under the original collision rule; this change does not make successor IDs or bindings inherit from the parent.

Archive/trash timestamps and retention policy remain unchanged. Repeated queued trash without a live row retains the existing recovery row. The original whole-library source/version guards remain before any admitted move.

## Exact guarded library backfill

The additive protocol method is:

```swift
func backfillPlannedDate(
    _ value: Date?,
    expected: CloudLibraryChange,
    owner: String
) async throws -> CloudLibraryChange?
```

Calling this method conveys known intent: nil means known clear. The protocol default returns nil so an unsupported custom repository cannot acknowledge a repair.

The GRDB implementation checks the exact owner, kind and ID; captured item and pending state; version and payload UTF-8 bytes; and an unread captured/current task. It retains full Task equality and an additional deterministic byte comparison of the captured and current task. A represented current value or clear is never overwritten by this repair.

The same transaction validates a non-nil date with the original TaskExport representability rule, updates only the two planning columns, requires one affected row, re-reads those columns, and updates only the pending payload. Placement, archive/trash stamp, sync version and pending flag stay unchanged. A row or metadata failure rolls back both writes. The existing rich-content repair API is byte-identical. Wire/Sync can chain the returned rich-content snapshot into this planning repair.

TaskExport's validator changes only from internal to package visibility. Its implementation is unchanged; GSDWire uses the same original finite/four-digit/millisecond authority.

### Date precision

The pinned GRDB 7.12.0 Date implementation stores UTC text with millisecond precision. The existing cloud-library codec uses sorted JSON keys and `millisecondsSince1970`. The backfill encodes the persisted Date read inside the transaction through that unchanged codec.

A new fractional test initially required the decoded JSON Task to be bit-identical to the raw GRDB Date. Actual archive and trash diagnostics showed a one-ULP difference in Date's reference Double: bits 4739337206782475895 versus 4739337206782475896, or 119.20928955078125 nanoseconds. Both presence flags were true, all nonplanning fields were equal, and the actual payload was byte-identical to the original codec applied to the stored Task.

The corrected new oracle therefore requires exact payload UTF-8 bytes from that original codec, full decoded Task equality to its round-trip, exact nonplanning Task equality, known flags, and the unchanged less-than-one-millisecond stored-date check. Product code and the codec were not changed to satisfy the test.

## Native evidence

The source base is `8feda5f39f87fd705e81e32ac9bd8984dd846108`. The combined candidate includes these seven local product files plus the separately owned five Wire/Sync product files. Both lanes use one compilation and distinct evidence rather than claiming a local-only binary.

| Phase | Actual result |
| --- | --- |
| Original local interface, 15 functions / 44 selected cases | 33 distinct preservation failures; 9 explicit passing controls. Two reset cases have start lines without a terminal function line, so no additional original PASS is inferred. |
| Original Wire/Sync, separate selection on the unchanged compiled product | Preserved in the Wire/Sync lane. Two newly authored error expectations were corrected against the original propagated error types; no original replay was claimed. |
| First combined candidate, 60 functions / 149 cases | **FAIL: 59 functions / 147 cases passed; the fractional archive/trash function failed its two cases.** |
| Fractional diagnostic, same assertion and unchanged product | **FAIL: 1 function / 2 cases**, with exact codec/Date values recorded. |
| Corrected fractional oracle | **PASS: 1 function / 2 cases**, at 23:44:42 UTC on 2026-12-04; no other cases replayed. |

The first combined failure and the diagnostic failure remain immutable. Final coverage is a composite of 147 prior passing cases and two targeted passing cases on unchanged product code; this document does not claim a new all-149 passing invocation.

The local candidate covers 37 functions / 99 cases. It retains all original 44 cases and adds 55 cases for source precedence, clear stopping fallback, exact SQL identity, malformed unrelated embedded data, current-row preservation, queue envelopes, rollback, repeated recovery, guarded metadata/row CAS, chained repair and fractional encoding. The controlled overlapping-writer test proves an awaited current-state outcome; it is not evidence of a measured natural contention window.

The companion selection contains 23 functions / 50 cases: 19 new Wire/Sync functions and four directly affected existing rich-content methods. No previous broad native or UI suite is replayed.

Source manifests bind all 388 compiled inputs before and after each run. Native children are reaped and their complete owned sessions are checked. The original baseline, first combined candidate, diagnostic and final composite Products are separately preserved with full byte/metadata manifests and independent file inodes before scratch reuse.

## Scope and remaining integration

This is the local persistence part of planned-date delivery. The separate Wire/Sync lane owns record Codable presence, mapping, unread-body repair and cursor contract changes. The server/PocketBase/gateway lane and VIZ consumers remain separate owners; this commit does not enable planned-date UI controls or claim deployed server acceptance.

Existing errors from external SQLite writers remain possible under the unchanged bounded retry policy. This change does not repair arbitrary malformed legacy payloads, introduce a date-ordering rule, or expand backup/import reset semantics.

Durable evidence is under `/mnt/development/projects/evidence/gsd-planned-date-preservation-ffe07f-20261204`. Key records are `product-edit-proof.json`, `candidate-fixture-append-proof.json`, `combined-green1-transfer-and-classification.json`, `fractional-diagnostic-values-and-preservation-transfer.json`, and `fractional-oracle-correction.json`. Final source/receipt binding is recorded alongside the seal.
