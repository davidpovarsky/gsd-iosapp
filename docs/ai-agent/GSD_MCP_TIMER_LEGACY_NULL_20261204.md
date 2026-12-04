# GSD MCP legacy timer null preservation — 2026-12-04

## Delivered behavior

Stopping a timer now includes the completed minutes of a valid legacy time entry whose `endedAt` is explicitly JSON `null`. The existing omitted-field representation continues to behave the same way. The stored history remains in its original shape; the patch does not replace null, invent exact end timestamps, reorder entries, or rewrite historical notes.

This repairs a concrete aggregate loss. With seven legacy minutes followed by a 92.125-second running entry, the original gateway reported and persisted one minute for the explicit-null form, while the otherwise identical omitted-field form correctly produced eight. A mixed history expected twelve minutes but produced five for the same reason.

Only the legacy-minute condition inside `stop_timer` changes:

```js
t.endedAt === undefined || t.endedAt === null
```

The original `endedAt === ''` running-entry lookup remains unchanged.

| Existing wire form | Preserved meaning |
| --- | --- |
| `endedAt` omitted | Legacy completed entry reconstructed from `minutes` |
| `endedAt: null` | The same optional legacy form; now counted by the gateway aggregate |
| `endedAt: ''` | Explicit running timer |
| Valid exact end timestamp | Exact elapsed duration remains authoritative |

The existing sum of completed durations is still floored once to whole minutes. Optional notes, exact history and rich-content bytes, account lookup, version CAS, timestamp rules, and completed request receipts remain unchanged.

## Original authority

Base: `1520567a5c91cbce5d190440a1b7c63956b922a1`.

- `GSDKit/Sources/GSDWire/PocketBaseTaskRecord.swift` declares `WireTimeEntry.endedAt` as optional and explicitly documents nil as legacy minute-only and empty string as running. Synthesized optional decoding treats an absent key and JSON null as nil.
- `GSDKit/Sources/GSDWire/TaskWireMapper.swift` reconstructs a nil exact end as start plus the stored minutes. It preserves the distinct explicit-empty running form.
- `GSDKit/Sources/GSDModel/TimeTracking.swift` and its existing tests establish completed-duration sum-then-floor behavior.
- The original PocketBase schema declares `time_entries` as a JSON field. The original guarded PATCH hook assigns it without per-entry null normalization. This was inspected as source; no PocketBase process or production service was run for this change.

The initial original-authority receipt binds nine files. A separate source-boundary receipt binds the original schema, guarded hook, and unchanged library helper.

| Source or proof | SHA-256 |
| --- | --- |
| Original gateway | `a972e5afbc68eeb75f791ed734964285ce6b3f487a0c4ec0ca76af0bf43b4651` |
| Candidate gateway | `381ab27b166f54165adc32d21d39a49fd0ae24abb92a6e36b4548044c2c9e328` |
| Unchanged focused fixture | `4e786da61798dacd555bbd56d0e12c3d0cd3f9bdb9ca77d9b407d375bcca502c` |
| Original authority receipt | `c0cdccfe3f380f6813f2f27f70b23b12e80725cc471c81068608ec5bd6d86c65` |
| PocketBase source boundary | `b8d5e6a8c0f5d17523f5cbaf8d17a4b2686b38fefcb5f6cf2a0e677202b75ce8` |
| Exact product reversal proof | `867698b0e2cca9b1017785fa42758b8ad99bdf25a2847dedfce5b6d0bd04b4c3` |

## Actual focused verification

The new tests use the original gateway HTTP, OAuth, tool dispatch, and request-ledger implementations with synthetic, owner-isolated PocketBase storage. They retain the accepted fixed-clock timer fixture; only its private temporary-directory name changes.

| Phase | Actual result | Raw log SHA-256 |
| --- | --- | --- |
| Unmodified original RED | 7 functions: 3 failed, 4 passed, zero skips | `0ddf31cf93e4cb329481d19bdb25873ee6e9bc86a50a0939bc1cfd8438878761` |
| Candidate, same fixture bytes | 7 passed, zero failures or skips | `3449baa223523ebb6e5a2234290cf719935cfd79ea953494a12e5b38a0b9cc3a` |
| Exactly two original affected stop controls | 2 passed, zero failures or skips | `bb3c498e1194a745afbaadc40229e0cd5e1550d9962c235687a1f4a90e548f71` |

There was no fixture correction. The original replay scenario failed at its first stop because of the same incorrect total; it is not reported as a separate replay defect.

The seven new functions verify:

1. Omitted end fields retain their original completed-minute contribution, with both retained and supplied notes.
2. Explicit null end fields produce the same total and preserve literal null, key presence, ordering, and valid Hebrew/decomposed text bytes.
3. Mixed null, omitted, and exact-ended history retains sum-then-floor across partial-minute intervals.
4. Exact end timestamps remain authoritative over per-entry floored minute fields.
5. Legacy null and omitted entries alone are not treated as running timers and produce the original no-running error without a row PATCH.
6. A completed stop receipt replays its original result after a later acknowledged title edit without another PocketBase call or overwriting that edit.
7. Missing and foreign-account histories retain the existing isolation and no row effects.

The two original affected functions are `Stopping timer in history 1000 preserves the original duration and note behavior` and the corresponding `1001` case. Other timer, native, and broad acceptance suites were not repeated.

All 23 gateway source/test/data files are bound before and after each phase. The RED and GREEN test files are identical, and exact reversal of the one production condition recovers the original gateway bytes. The owned supervisors, child processes, and sessions are terminal without cleanup signals.

## Remaining boundaries

This is a focused gateway aggregate repair. It is not a claim of production PocketBase acceptance, a new native decoder run, or general cross-client equivalence for arbitrary malformed, negative, or nonfinite legacy data.

The separate original `cloud/pocketbase/pb_hooks/gsd_library_helpers.js` archive/trash conversion also distinguishes undefined from null. That path is unchanged and remains a separately identified follow-up; this delivery does not claim to repair archived legacy time-entry conversion.

No native engine, UI, SDK, schema, retry policy, global timeout, production deployment, or TestFlight build changes. Earlier Saved contention and asynchronous reminder ordering remain separate work.

Immutable evidence directory:

`/mnt/development/projects/evidence/gsd-mcp-timer-legacy-null-ffe07f-20261204`

It contains the allocation, original authorities, PocketBase source boundary, original RED classification, exact product reversal, unchanged-fixture GREEN, two affected controls, source/process bindings, `verification.json`, and final commit seal. The independent source and final evidence reviews are bound in that handoff.
