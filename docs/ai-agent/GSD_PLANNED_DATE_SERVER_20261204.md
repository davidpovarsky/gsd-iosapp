# Canonical planned-date server boundary

Status: candidate runtime evidence complete for this scoped contract; independent final source review is pending. This is not end-to-end App or production acceptance.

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
