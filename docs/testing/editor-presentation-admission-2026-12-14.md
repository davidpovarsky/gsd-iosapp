# Retained workspace editor save admission — 2026-12-14

## Result and scope

The workspace task editor now retains the admission predicate captured when the
workspace action opened it. An asynchronous save checks that predicate before
preparing the latest draft and again after preparation, immediately before
dispatching to the original TaskStore. Save is unavailable once that predicate
has expired.

This fixes the source gap previously recorded in RICH05 comment
1221172650154450. It does **not** establish the cause of the separate iPad Hebrew
RICH05 failure in which a saved task card existed behind a blank New Task sheet.
RICH05 remains open. No lost-save claim follows from that screenshot.

This boundary does not cancel or roll back a transaction already admitted to
TaskStore. Other editor callers retain the compatible default predicate; this
change binds editors launched by GSDTaskWorkspaceView.

## Source

- Product base: `183f649b0ed3238f5d9472e5c960033627ed32d5`,
  integration/gsd-history-sync-20261211-a6e3a837.
- Atlas adoption: `5049b8f61682949e307530c3c0ba01dfc00bfe68`, a cherry-pick
  of the six documentation files in `31347bcd97a82110ff7c501f4722e8c2706c14d8`.
  The divergent main branch's product code was not merged.
- Regression/extraction baseline: `345838e157907995ad9decaf045d48a03d05400a`.
  This extracts the existing Store dispatch without adding admission guards.
- Fixed product source: `2e5f37ec228b1e4bff8905d47579d52310ea25bc`.

Production changes are limited to EditorRequest.swift, TaskEditorView.swift, and
GSDTaskWorkspaceView.swift. The existing request enum now retains its opening
predicate. The small internal TaskEditorSave helper calls the original create or
saveEdits path, including EditorMerge.untouched. Renderer commit, pending
tag/subtask handling, all draft fields, validation errors, the missing-task
result and the final dismiss action retain their original behavior.

## Focused native regression

The existing Acceptance/GSDWorkspaceMutationAdmissionTests.swift keeps all four
original test methods and gains three:

1. Revoke the captured account lease while editor preparation is suspended.
   Both create and edit must fail with staleContext, zero SQL writes and
   unchanged task rows/outbox. Account A -> unresolved -> A cannot revive the
   retained predicate.
2. Reject an already revoked predicate without entering preparation or the
   repository.
3. Current and default-compatible predicates preserve original create and
   three-way-merge behavior, including a concurrent completion and the actual
   persisted outbox payload.

These are real TaskStore, AppDatabase, GRDB task/sync repositories and original
SessionStore/observation tests. The preparation gate suspends only the draft
preparation boundary. It does not replace a task engine, renderer, repository or
persistence implementation. The existing compile-only SyncCoordinator fixture
traps on use; SessionStore receives coordinator:nil and the test network layer
rejects requests.

The focused package compiles the original workspace mutation/request source
files as the GSDHanlinAgent module, the original app identity/presentation helper
files plus EditorRequest.swift as the consumer, and the unmodified original
HanlinHostContracts/PlatformContracts sources. It is not a full GSDHanlinAgent,
Hanlin SDK or app build. Hanlin's renderer UI is not driven by this fixture.

All five resolved dependencies match the product lockfile: GRDB 7.12.0 at
92a554cd, TaskVisualizationKit 0c7bb1da, AdvancedKanban 17c09367, ForceGraph
55354c76 and SwiftFlow b8d018fb. The SDK source input is the existing materialized
53492f1a tree; 45 exact file hashes and the package manifest are retained below.

## Execution evidence

Host: Mac1 / scaleway-mac, normal m1 user, Xcode 27.0 (27A266a), Apple Swift 6.4,
arm64 macOS 27.0. Work root:
`/Users/m1/builds/gsd-editor-admission-dan-3f14851c`.

The identical command was used for RED and GREEN:

```sh
xcrun swift test \
  --package-path /Users/m1/builds/gsd-editor-admission-dan-3f14851c/admission \
  --scratch-path /Users/m1/builds/gsd-editor-admission-dan-3f14851c/swift-build \
  --jobs 2 --filter GSDWorkspaceMutationAdmissionTests
```

| Source | Result | Product assertions | Observed resource peak |
| --- | --- | --- | --- |
| 345838e baseline | exit 1, 7 methods, 11 expected assertion failures, zero unexpected failures | Four original methods and valid/default save passed; both revoked-save methods failed | 537,214,976 B owned RSS; 944,566,272 B incremental allocation |
| 2e5f37ec fixed | exit 0, 7 methods, zero failures | All original and new methods passed | 367,755,264 B owned RSS; 249,856 B incremental allocation |

The baseline finished at 00:27:29 UTC and fixed run at 00:28:43 UTC on
2026-12-14. Both completed naturally. Their process groups, 36792 and 38619,
were empty in their own closure and a later 00:29:34 UTC observation.

A separate `swiftc -frontend -parse` of the three changed app Swift files for
arm64-apple-ios27.0-simulator exited zero. This is a syntax check, **not** a full
app typecheck, simulator launch, UI acceptance, physical-device test or RICH05
closure. No distribution build, signing, pin update or TestFlight action occurred.

Evidence is retained byte-for-byte in
[evidence/editor-admission-20261214](evidence/editor-admission-20261214/):

- baseline-inputs.json and candidate-inputs.json: exact source maps and hashes.
- baseline-result.json / baseline.log: actual failing regression.
- candidate-result.json / candidate.log: actual passing regression.
- admission/Package.swift and Package.resolved: exact focused compilation setup.
- swift-parse-result.json: limited syntax-check command and result.

Baseline log SHA-256:
`b2b3549260dbc1414d7a053b7c668a128fa7f5daf2913e7f99ec032ef9f22879`.
Fixed log SHA-256:
`8b3edb9e28e8fc270e67de6c5d5d6fbb6e726b62b813e3503d59c22332088b46`.

For reproduction in another isolated root, place the indicated product checkout
in a sibling directory named `source`, copy the retained package files to
`admission`, and materialize every source-map entry at its recorded relative
fixture path from the verified product or SDK input. Verify all hashes before
running the command with the new root. Do not reuse another owner's writable
scratch build directory.

## Remaining acceptance

Codex retains overall integration and distribution. A full app typecheck and
the original UI acceptance for retained workspace editors remain necessary
before claiming device acceptance. The independent blank-sheet RICH05
reproduction still requires its original native scenario and source/install
binding.
