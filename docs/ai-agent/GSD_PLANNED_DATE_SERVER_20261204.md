# Canonical planned-date server boundary

Status: scoped server contract qualified by independent final source review on 2026-12-07. Retained phase evidence is source-qualified; this is not a fresh full-suite run or end-to-end App/production acceptance.

Base: `8feda5f39f87fd705e81e32ac9bd8984dd846108`. This lane extends the existing PocketBase server and original gateway recurrence function. It does not deploy to Oracle or create another server, plugin, renderer or transaction engine.

## Contract

`planned_date` is an optional PocketBase DateField. Its ordinary zero form is the empty string. The original native WireDate already accepts both PocketBase space-separated dates and ISO dates. Missing update keys preserve the current field; explicit null or empty is a represented clear; a valid nonempty date is a represented value. Invalid nonempty dates and wrong types are refused, never silently converted to clear. The original four-digit, millisecond date representation is retained.

The existing library converter maps the field to the Task payload's numeric millisecond `plannedDate`, or explicit null. An absent wire key remains absent in a payload. All other converter fields, including the original rich string and legacy timer conversion, retain their original code.

For an incoming archive/trash payload with no planning field, the original transaction retains the first represented state from current live row, destination placement, then other placement. A known clear stops fallback. Explicit incoming planning wins. With no known source, the payload stays unread and its original bytes are retained. View payloads and deleted library items retain their original paths. New lookup failures throw and abort; they are not turned into absence.

Old-client create/restore requests without `planned_date` use the original native recovery preference, trash then archive, restricted to the same authenticated owner and task ID and nondeleted payloads. Explicit create input wins. The new `gsd_planned_date.pb.js` extends the original request chain and uses the current `e.app` transaction, so it composes with the unchanged dataset-generation hook. It does not alter owner rules, dataset tokens, clocks, the original `e.next()` chain, or dataset reset. The old untracked dataset-generation checkout was not touched or claimed.

Gateway recurrence reuses the original UTC daily/weekly/monthly arithmetic separately for planning and due dates. It retains the existing month-end clamp. It does not impose a planning-versus-due ordering rule. A successor outside the supported four-digit representation is refused before dispatch; invalid guarded successors roll back the existing parent transaction.

## Scope and ownership

The seven paths are the optional-field migration, `gsd_guarded.pb.js`, `gsd_library_helpers.js`, new `gsd_planned_date.pb.js`, the original gateway `task-domain.mjs`, one new contract fixture and this document. `gsd_dataset.pb.js` remains byte-identical (`c1bc9e733936c26718e1ce55db9082b289cc751e8bb8a5fe8c494027936c4fd9`).

Initial audit `730954cc` covered 64 worktrees. Six free paths were allocated in `cc718766`; the separate new request hook was absent and unclaimed in the fresh 61-worktree audit `edbd138a`, then allocated by `15104077`. Local Store preservation and native Wire/Sync are disjoint sibling lanes. VIZ planning stays disabled until the whole contract qualifies.

## Actual original gate

The frozen fixture (`06e4c46af3deefb6a7647bc34e9c0c908bebf8f8416174cb4739e4aa9ba135b7`) uses the existing domain converter, recurrence function and real PocketBase HTTP APIs. It executed 21 tests once on the unchanged base: **1 pass, 20 failures, zero cancelled or skipped**. Raw SHA256: `5ad58ccb7c5564ea93777b8d560819300f4da10698da091c8e74e5bf4d4e2170`.

Failures include missing field exposure, original guarded-whitelist refusal, discarded planning in archive/trash conversions and existing recovery payloads, no independent recurrence advance, and acceptance of invalid planning. Cases failing at the absent schema do not independently prove all later assertions in those cases. The ordinary unread library/view control passed. The full original failure remains unchanged.

The original PocketBase 0.40.6 binary SHA256 is `8e9805c9d92c50a4ff2bce97579d13e2ddfa138cab10cf6f9e8f6db8016ffa30`. Only two synthetic accounts and a fresh private database were used. The Node process/session 139235 and owned PocketBase 139257 closed; no session members remained. Source before/after matched. The fixture's normal own PocketBase SIGTERM closed with exit zero; the outer controller sent no signal.

Controller `6daa8ef7a89c973c7c4e75df6756f92ae42c8fa9b8a171e26a2303602ecc23a7` records full source bindings, raw TAP, actual child closure and unchanged binary. Evidence is in `gsd-planned-date-server-ffe07f-20261204`; no original soaks, native Apple gates or unrelated tests were repeated.

## Candidate execution and the original decoder correction

The first executed candidate retained the same 21-test fixture and produced **9 passes / 12 failures**. Raw SHA256: `2312337d7a619f71db6c28d1b7d3bc590f268a7a0e9f907d82757325a11f1b51`. Its failures occurred when creating an explicitly planned row: PocketBase 0.40.6 had already converted the cached RequestInfo date value into an internal DateTime object. A single synthetic diagnostic (`ffff8a4ddbefa30009fd286365fb1931b091eb6625782e5eae4bacdebc73ab7e`) recorded the actual object/string/JSON forms while leaving candidate sources unchanged.

The only product correction was in the new create hook. It rebinds that one represented field through the original `DynamicModel` / `bindBody` decoder, which preserves the input distinction before validating it. This also prevents PocketBase DateField's intentional permissive preparation from turning invalid raw input into an implicit clear. It adds no JSON parser or stream replacement. The original v0.40.6 router's body rereader is retained.

Exactly the **12 previously failed functions** then ran on the unchanged fixture: **12 passes, zero failures, skipped or cancelled**. Raw SHA256: `7798ff86c82820affe6983da094ac8e5aa03b583f9f975a8c764adbc9da5e6e8`. Source before/after remained identical; Node session 199631 and its owned PocketBase process closed. The other nine cases retain their prior passing evidence and unchanged source branches. This is **9 prior passes + 12 targeted passes**, not a newly executed full 21-test pass.

The full original failure and first-candidate failure remain immutable. An earlier candidate preparation refused three safe-edit backup files before starting any test; those exact original blobs were preserved outside the source tree, with relocation receipt `f965b7d4`, without weakening the exact-path check. Controller v2 differs only by explicit test-name selection; its lifecycle and budgets are unchanged.

## Original platform references

- [PocketBase DateField and zero forms](https://pocketbase.io/docs/collections/)
- [Original transaction API and nested transactions using the current txApp](https://pocketbase.io/docs/js-database/)
- [Original record request hook chain](https://pocketbase.io/docs/js-event-hooks/)
- [Original 0.40.6 body decoder and automatic rereader](https://github.com/pocketbase/pocketbase/blob/v0.40.6/tools/router/event.go)
- [Original 0.40.6 DateField preparation and validation](https://github.com/pocketbase/pocketbase/blob/v0.40.6/core/field_date.go)

These are design references; actual acceptance is bound to the original installed binary and the retained HTTP evidence. Server deployment, full native sync acceptance, AI authoring of new planning arguments, App UI, multi-window behavior and TestFlight remain separate open gates.

## Civil date rejection found during independent source review

The candidate `d20efbcea847298c29812931a25fdffc73624a83` is retained as a distinct,
clean source checkpoint. The independent source chain
`root-planned-server-civil-source-review.json` SHA-256
`e787b7e9753a0f428d3dc66838109f798a893e193ecb4810e84e91bff84a7f31`
binds eleven original PocketBase, Goja, cast and Go source files. PocketBase
0.40.6 pins Goja `64adc8bb4d51` and cast 1.10.0. Its JavaScript date parser
normalizes impossible civil days and permits exact 24:00, while the original
optional DateField preparation discards a failed Go date conversion and can
return the empty field value.

This was then reproduced through the actual original binary, rather than
inferred only from JavaScript behavior. Eight added cases preserve the entire
earlier 21-case fixture exactly (inverse receipt `37d8fcec`, extended fixture
`731e5954120d5f25f9870c06be993f0e5dfcff236fbed2b0a31140d6a212baed`).
They cover 2026-02-30 and 2026-12-04 24:00 separately in domain conversion,
record creation and guarded update, plus valid leap-day and offset controls.

On unchanged `d20ef` product source, the eight selected cases produced two
control passes and six failures. Each invalid create returned 200 and stored
an empty date; each invalid guarded update returned 204, cleared the previous
date and committed the accompanying title change. Original raw log:
`78b5e050758d60336c2549e3d892728bd7351da701b4ce3bef43093cb776ac29`;
result `fa1d48288e1093c151aea5e1dcc19c15ea1532da22cbe4957bca88b5d69b8fa4`.
Node session 333672 closed and source bytes remained unchanged.

The only product correction is inside `plannedMillisFromWire`: validate
Gregorian month/day/leap-year and civil hour/minute/second ranges before the
same existing date parse and representability checks. The accepted timezone
grammar, optional missing/null/empty semantics, all other helper functions,
the existing due-date parser and the original recurrence arithmetic are
unchanged. The complete helper inversely reconstructs the prior candidate
exactly; candidate freeze `680bd7fc` binds final helper
`7d80f56cbb150c7c4476cbd002f6e1fb3003dd006c60c7ceb3955de074b5c46a`.

The same eight cases passed on that correction at 2026-12-04 23:47:04 UTC:
8 tests, 8 pass, zero failures, skips or cancellations; raw log
`075c51979a4a32caddfd7d051aa74d44562cda40452d488210b95d6a68e6fac5`.
Node session 334595 and its owned PocketBase process closed without controller
cleanup signals, and all source inputs remained unchanged. Valid leap dates
(including the domain year-zero control), offsets and millisecond precision
remain accepted. No earlier successful 21-case gate was replayed.

The first attempt to launch these new cases stopped at the controller's old
fixture-hash assertion, before Node or PocketBase started. That zero-test
failure is retained as `47e28cc2`. A separate controller changes only the
fixture SHA pin, with a byte-exact inverse to the accepted controller
(`c34cdde4`; final controller `44f03d01`). No time budget, lifecycle guard,
source comparison or test assertion was weakened.

The evidence is therefore nine earlier passes, twelve targeted passes after
the raw-body fix, and eight new civil-boundary passes. It is not a fresh
29-case full run. Native GSD local/Wire qualifications, UI interaction,
production deployment, full app acceptance and TestFlight remain separate
requirements.

## 2026-12-05 next completion: PocketBase zero instant
Conversation conv-a81ecac4a0fd467489df337f56ebd9e5; root agent-9c13910eff5546c78338a21f116b0dd7.

The late c858bbd source retained seven failing storage-sentinel cases from the previous session. Six exposed a real optional DateField loss at Go's zero instant: an accepted represented date could become an empty field, including during guarded updates and library operations. The seventh exposed a Node oracle issue with PocketBase's space-separated year 0001 format. Its replacement checks the exact original wire string before parsing the normalized ISO separator. None of the prior 29 assertions changed.

Fixture commit 254f8858f55ff7aec2937714989cebca92bb078a: test SHA-256 39cdffe03689274006f9f83964dfa5fc7ef032004ed00bee4c5efda630811752.
An unchanged-product neighbor control passed 1/1, raw SHA-256 5d2e899d7ef2658243662e23df679f95cc025dd3a6a1aa8889d18b85b04ccb0d.
Product commit 88c37fc64d9cca791dc92ef09fe56634cf7dfb15 adds a guard only to the original representableMillis helper for the exact encoded value 0001-01-01T00:00:00.000Z. Null, empty, missing, preceding and following representable milliseconds retain their contracts.

The seven affected tests passed 7/7 with the original PocketBase 0.40.6 binary (SHA-256 8e9805c9d92c50a4ff2bce97579d13e2ddfa138cab10cf6f9e8f6db8016ffa30), Node v24.22.0, isolated synthetic databases, and no production writes. Raw result SHA-256 907f8ab5d46801b5d6d7cc4fea211fc35b8b7575662b60802c2919bddfff51e0. All 34 source inputs were identical before and after; each process session closed without remaining members. Prior failures remain preserved. This is a scoped acceptance, not a rerun of all earlier tests or evidence of a deployed release.

Closed raw evidence and controllers are preserved at /Users/m1/builds/gsd-next-cloud-evidence-a81ecac4. Native formatter validation is being aligned separately using the original encoding contract. Next work is exposing canonical planning writes through the existing MCP/native AI tool surface.

## 2026-12-07 independent final source review

The root reviewer verified the actual retained per-case results, source bindings and process closure receipts, then compared the final server paths with integrated source 9dc12ce94a70815a692d596f1084e5ff35a1b882. All original21 cases are covered by nine unaffected passes plus the exact twelve targeted passes. Eight civil-boundary cases and seven later zero-instant cases retain their separate source-qualified results. No fresh36-case run is claimed.

The create hook, guarded transaction, optional migration and final helper are byte-identical to88c37fc. The dataset hook and prior migrations remain unchanged. Later gateway changes add the original planning validator; the qualified recurrence body remains byte-identical. The fixture retains every original21 assertion.

The earlier29 raw TAP files are not present in the historical GCP directory. This review rehashed their retained machine results and closure receipts, and read their per-case outcomes; it does not claim a fresh rehash of those missing TAP files. The later seven-case raw TAP and its containing archive were independently read and rehashed. Exact attribution and limitations are in [the review receipt](../development/GSD_PLANNED_DATE_SERVER_REVIEW_20261207.json). Server-contract task1221188352505634 can close; UI, device, deployment and distribution gates remain separate.
