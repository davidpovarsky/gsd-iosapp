# GSD library payload and legacy timer preservation

Date: 2026-12-04
Base: `00ffde5639eeab94e2812bc6f34bcb659534c1b8`
Scope: the existing guarded task archive/trash producer and its original domain mapper.

## Result

The focused candidate passed all **9 tests** against the original helper and an actual isolated **PocketBase 0.40.6** process. These are four helper tests and five HTTP tests, with zero skipped or cancelled cases. The HTTP phase made 52 requests using two synthetic accounts and a new private data directory.

Two production expressions changed:

- The sole guarded library producer obtains the same public record fields through PocketBase's original `Record.marshalJSON()`, `toString`, and `JSON.parse` before calling the existing mapper.
- The original minute-based history branch accepts both an omitted `endedAt` and `endedAt: null`.

The original authentication, owner/version checks, transaction, strict prior-version comparison, library save, task deletion and erase branch remain unchanged. The schema and migrations remain unchanged.

## Original failures and authority

### Historical timer null

The original Swift `WireTimeEntry` optional end and `TaskWireMapper` accept an omitted/null end as the legacy minute-based representation. An exact empty string represents a running wire timer. The library mapper tested only `undefined`, so explicit null lost the closed interval's end.

The original exported JavaScript module produced **2 failures and 2 passing controls**. The failed expectations used the same seven-minute history in omitted/null forms, plus zero-minute and fractional-start controls. Exact-ended, explicitly running and empty-history behavior passed.

The change preserves the original date parser, minute arithmetic, ordering, notes and authored values. It adds no truncation or normalization.

### PocketBase public-record JSON boundary

The first actual PocketBase run produced **3 failures and 2 passing controls**. The three archive/trash history cases failed at their earlier authored-array assertions, before reaching their timer assertions. PocketBase `publicExport()` exposed JSON fields as JSONRaw byte arrays at the Goja boundary:

| Field | Original observed result |
| --- | --- |
| `tags`, `subtasks`, `dependencies` | UTF-8 JSON byte arrays instead of the authored arrays |
| `time_entries` | One authored entry became 123 zero-valued, ID-less mapped entries; the three-entry control became 415 |
| `rich_content` | The original text remained byte-identical |

Foreign-account/version-refusal and explicit-erase controls passed. These are two demonstrated product defects, not five independent bugs.

The exact test binary was already qualified for this project's synthetic testing:

- Version: `pocketbase version 0.40.6`.
- SHA-256: `8e9805c9d92c50a4ff2bce97579d13e2ddfa138cab10cf6f9e8f6db8016ffa30`.
- The repository documents PocketBase 0.40+ support. This does not identify the current Oracle production version.
- The binary-generated `types.d.ts` has SHA-256 `b48ee6eeec94d7803562e76411522c3875064c0eccb0be24cebc33e9bba809a3`. Its Record contract states that `marshalJSON` serializes the PublicExport field set; the global `toString` accepts the documented string/byte representation.

The [official JavaScript record documentation](https://pocketbase.io/docs/js-records/) also documents the raw JSON-field boundary. The [Record API](https://pocketbase.io/jsvm/interfaces/core.Record.html) documents the public-field serializer. The generated declarations from the actual 0.40.6 test binary are the version-specific authority used here.

The producer now uses:

```javascript
JSON.stringify(helper.domainTask(JSON.parse(toString(task.marshalJSON()))))
```

A serialization or parse error still occurs inside the original transaction, before saving the library record or deleting the live task. There is no byte-array heuristic, per-field coercion table or replacement payload engine.

## Focused candidate coverage

| Cases | Assertions |
| --- | --- |
| Helper: omitted and null | Same closed interval, unchanged caller data, notes and rich text |
| Helper: zero/fractional start | Zero-minute closure, millisecond start precision and stable IDs/order |
| Helper: exact/running/history | Original exact-ended and empty-string running semantics; authored arrays and unrelated fields |
| Helper: empty history | Missing, null and empty arrays; original optional rich-field representation |
| Actual PocketBase archive | Paired omitted/null entries, library payload arrays/notes/rich text, live-row removal and foreign isolation |
| Actual PocketBase trash | The same preservation through the trash route |
| Actual PocketBase mixed history | Exact-ended, running and legacy entries keep their order and notes |
| Actual PocketBase refusals | Foreign owner and stale version retain the live row and leave both library collections empty |
| Actual PocketBase erase | Original deletion with no archive or trash payload |

Candidate source SHA-256 values:

- Helper: `1d6b3eafb25b9ce0245d11474eb9b40f1d1c73ea69b4ab5089d5704faf24667c`.
- Guarded producer: `c0e8ba23674c548442e60c92a2c4b4b70ab20bf648223aa2ea77b18343acebf0`.
- Final fixture: `e3b9ee5229efd74a4e83d725fc4552a8afbdda187725e94005aa3aac9bcb9bba`.

All 11 bound PocketBase source/test files and the binary matched before and after the candidate run. No source changed while the process ran.

## Evidence and fixture distinction

Evidence directory:

`/mnt/development/projects/evidence/gsd-library-timer-legacy-null-ffe07f-20261204`

| Phase | Result | Raw TAP SHA-256 |
| --- | --- | --- |
| Original helper | 2 failed, 2 passed | `53838851738fbf6b251a5e1247e48d62dda522ddcf8d7f679cf9216b662dc67e` |
| Original PocketBase | 3 failed, 2 passed | `663826cac6fa27dfdc9c869b86009ef924e256df89f639a63f22f5df1df9dd93` |
| Candidate combined | 9 passed | `9257681b367bf06c73985173b00fb7881ef13a7377a06f5edeb0c11d7ecb28fc` |

The candidate ended at **17:58:05 UTC**, with exit 0. Its result receipt is `f59639212d6906e290105588f9e6eeaef68b32f7e71c630e040b34855d43b459`.

The original RED fixture was `89811309a4fcedd4196b2ce63d6c8b54e0a071caaefb53ec0ed3d8540e58dff6`. A separate peer-requested lifecycle correction changed only error/close bookkeeping: an error event is recorded, only close proves process closure, and recorded errors fail after evidence is saved. All nine test bodies and their expectations are byte-identical. The exact reversible fixture proof is `e7ad9ae11a90d17e32cb551812e90beb3c58ac5b69a0ed5e85816f9de9b6e86f`. The earlier RED results remain attributed to their original fixture.

The Node parent and its private session closed without fallback cleanup signals. The owned PocketBase process closed with code 0 after its normal fixture SIGTERM, with no child errors and no SIGKILL. Raw data, logs, source copies and the original controller remain preserved privately; no credentials or database are included in this commit.

Preparation-only failures remain separately recorded: an initial nonexistent Node path, a Python metadata-literal error before any product write, and generic transport failures whose readback showed unchanged product files. None is counted as a product RED or a native test failure.

Independent source/controller review `09957004a44038ccedc4fc0f3219d3c6827f600f9ca8fd0a40053b95e8f62716` covers the exact two product replacements, the fixture lifecycle correction and original evidence. The final verification and sealed receipt bind the committed files to the actual results.

## Reproduction

From a checkout, select an explicit qualified PocketBase binary and a new evidence directory:

```bash
GSD_LIBRARY_TEST_MODE=all \
GSD_POCKETBASE_BIN=/path/to/pocketbase \
GSD_POCKETBASE_SHA256=8e9805c9d92c50a4ff2bce97579d13e2ddfa138cab10cf6f9e8f6db8016ffa30 \
GSD_LIBRARY_EVIDENCE_DIR=/new/private/library-test-run \
node --test --test-reporter=tap --test-concurrency=1 \
  cloud/pocketbase/library-timer-legacy-null.test.mjs
```

The fixture creates its own data/hooks/migrations under that directory and binds only to loopback. It refuses to reuse an existing PocketBase subdirectory. The accepted run used Node 24.22.0 and the preserved outer controller with owned-session cleanup.

## Limits

This fixes future archive/trash payload creation through the existing guarded route. **Previously malformed archive/trash payloads are not migrated or repaired.** The tests verify serialized rich text bytes; they do not establish Hanlin rendering or native restore acceptance.

No Oracle service/data, authentication contract, schema, original engine, native package, UI or TestFlight artifact changed. There is no production, load, universal malformed-legacy-data, full-suite or physical-device acceptance claim. Existing native evidence remains scoped to its original source and tests.
