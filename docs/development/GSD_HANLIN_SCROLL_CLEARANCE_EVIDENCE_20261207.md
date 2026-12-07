# Native Hanlin scroll clearance — 2026-12-07

Conversation: conv-c301f03200624144b2dfbfffdd80bc58. Owner: /root/gsd_native.
This is a scoped original-host correction. No SDK, store, tool, account, or auth implementation changes.

## Observed failure on 57fb652

The fresh English iPhone profile job_7f0ca3f6106c failed both selected cases. The original navigation case reached Browse and failed its strict no-intersection assertion: the original floating capsule covered the Recurring Tasks row's trailing count. The screenshot is preserved at .native-validation/iphone-en-browse-overlap-57fb652.jpg; original xcresult attachments and recording remain intact. The complete log SHA-256 is a55024803829ef4c51750b0198cbe3b5a9116cd866cf70cb65e4b1c4a058f9cf.

The provider case failed before Send at the existing 10-second stable keyboard/input predicate. Its video shows the keyboard and enabled Send visibly present, while accessibility requests consumed the deadline and the final debug hierarchy contained only the application root. This does not establish a product keyboard defect. The assertion and timeout remain unchanged. New runs will preserve the same strict predicate.

The Hebrew real-provider cases had already passed on fresh iPhone (job_3101e6a81651) and iPad (job_4f1c9cedaec7) at 57fb652, including both real tool results, canonical task identity, original inline and expanded workspace, and editor interaction. The original launcher/draft cases also passed on both families. These are exact-source historical receipts; this host change requires fresh affected layout acceptance before a current-source completion claim.

## Correction

The host measures the original HanlinLauncher and supplies bottom content margins only to native scroll content for floatingCapsule and quickComposer. The viewport/background still extend below the control. There is no fixed AI bar or reserved white strip. toolbarCapsule supplies nil, preserving native system margins. Existing original SDK launcher, presentation controller, draft and task engines are unchanged.

The Browse List receives a stable accessibility identifier. Navigation acceptance now scrolls that actual List until a target is both hittable and disjoint from the actual launcher. It retains the exact localized recurring label, no-intersection, and real destination assertions. It additionally checks the final built-in row and verifies the List viewport extends beneath the floating launcher.

The existing three-mode launcher/draft case retains all original sheet/inspector/draft checks. On iPhone it additionally checks the final Browse row is reachable in all three modes, verifies no floating control remains in toolbar mode, captures the layout, and opens the real Ready to Work destination. Localized names are taken from the shipped catalog.

## Validation status

Source reviewed and diff whitespace check passed. Signed warm-cache build and affected native acceptance are pending at this commit. No release or current 21/21 claim is made here. The prior 21 receipt/source qualification remains in GSD_NATIVE_ACCEPTANCE_REUSE_C301F032_20261207.md and its JSON manifest; prior 1,804-test core receipts remain historical at their recorded source.


## First current-source result and review follow-up
The signed 8c2bd0c build passed (job_57f557441ac2). Fresh English iPhone job_c4ae916be37f then passed all three selected tests with zero skips: original navigation, original real-provider tools/workspace/editor, and all three original launcher/draft modes plus final-row navigation. The log SHA-256 is f7a7e29c394e2bd0d2db4d2d56b9daa571c1a1238d5e85cd9ff4cc752a0ccdfe. The unchanged 10-second keyboard readiness predicate passed.

Review added a defensive direction choice to the bounded test-only scrolling helper: an observed row above the viewport scrolls down; other obscured/below targets scroll up. All strict label, no-intersection, real-task and destination assertions remain. This follow-up changes no product, SDK, cloud, dependency, or asset input. Its successful 8c runtime receipts remain qualified by exact app-input equivalence; the remaining native profiles use the revised helper.


## Smaller iPad original navigation coverage
The original 13-inch iPad receipt native-r5-ipad-en-base-r1 records iPad Pro 13-inch (M5), iOS27.0/24A434. The current 11-inch iPad has the same runtime but a shorter landscape viewport. On 0684c96, job_6ca2c9da0e5e passed the complete real-provider test (87.272 seconds), while navigation failed before the editor because the initial Sidebar Settings cell was below the viewport. Its original video and full hierarchy show the normal native Sidebar and Matrix, with Library after the nine Smart Views. This is not an inactive Hanlin panel or keyboard failure.

The test navigation helper now performs bounded gestures in the actual native Sidebar CollectionView to reveal the same canonical Cell identifier, preserving uniqueness, existence, hittability and the real tap. Matrix geometry is captured before revealing Settings and the Matrix row is restored before the original accessibility audit. No product input changed; no assertion was removed or weakened. These additional smaller-window gestures are also used for the real cloud account path.


## Matrix card-center investigation
The b531186 EN iPad navigation rerun (job_0a295268d4c3) passed genuine Sidebar reveal/restore and the original element-description audit, then failed because an ordinary tap of task-card-demo-deck did not open the editor. The exact task remained active and the before/after video showed no modal overlay. The log SHA-256 is dd7649fb321325dfcfe0c17d0cd9476bcd1a5c839b449a552a235dcb21732c35.

The recorded event targeted the app PID. Its portrait coordinates (272.25, 544.5) match the landscape-left transform of the card center (544.5, 561.75) in an 834-point-high window. This alone does not prove dispatch to the intended gesture handler.

An additional paired regression now performs that same real card-center/editor assertion with original floatingCapsule and toolbarCapsule placements. Both modes retain strict assertions; collecting the second mode does not suppress any first-mode failure. No production implementation changed for this experiment. Its purpose is to separate host scroll-clearance geometry from other native presentation/touch effects before choosing a product fix.

## Bounded matrix scroll-margin follow-up

The paired actual card-center test on 422ef7d ran the same canonical demo-deck
card at frame [346,503.5,397,116.5] on the same 11-inch iPad, using the same
product binary. Floating mode failed the unchanged editor-open assertion; toolbar
mode opened the genuine editor, asserted its exact title and dismissed it. The
overall test remains failed (job job_3896d9dbac33, log SHA-256
df6c2f124311cc18f0bd348c5e92763f0daee2282dc9ce0631a407b3ab655c6f).
The raw result and both-mode observations are retained in
.native-validation/matrix-card-placements-ipad-en-422ef7d.*.

The candidate restores the native automatic bottom content margin on the bounded
original QuadrantCell scroll view. The outer matrix and Browse retain the
measured floating/quick launcher clearance. This is a scoped hypothesis under
native validation, not a declared acceptance pass. No gesture, task engine,
editor presentation, SDK component, or original failing assertion was replaced.

The regression additionally covers quick-composer mode and the actual last
demo-downloads card in the bottom quadrant. It scrolls through the measured
gap between the original columns, then requires full card visibility, no launcher
intersection, a viewport extending behind the floating launcher, and the real
canonical editor/title/Cancel flow. Native results must be attached before this
candidate can be accepted.

API reference: Apple's contentMargins documentation states that a matching
placement lower in the view hierarchy overrides a margin higher in that hierarchy:
https://developer.apple.com/documentation/swiftui/view/contentmargins(_:_:for:)-1lt8b

### Bounded matrix candidate accepted on the affected English iPad path

Exact source f9708fe37d8c62dfeaa677f47b0bac1375fba3e5 with canonical SDK
53492f1a3bdc837e8d507968326e5e803566cf4b passed both selected native tests in
job job_159f65326bec: 2/2 PASS, zero skipped, 461.05 seconds total.
The original navigation/editor/charts/RTL case passed in 298.279 seconds;
the three-placement real card-center and bottom-card regression passed in
129.998 seconds. Log SHA-256:
8f1b0e8586930ccac94d68a7152ba1b80b2ad6dbdc9f8386a4afcfb4b5d4c2b2.
Receipt: .native-validation/matrix-margin-ipad-en-f9708fe.json.

The failing 422ef7d floating result remains preserved. The only production
difference for this correction is the bounded QuadrantCell's automatic bottom
content margin. The original outer Matrix and Browse clearance, real card
gesture, canonical editor, SDK launcher, and strict assertions remain intact.

The next runner adds explicit checks to the already-required launcher/draft
case: before any activation, model setup and chat content are absent; after
closing, the original launcher is hittable, chat content is unmounted, and model
setup remains absent. These are additional assertions, not an assertion
retroactively attributed to an older receipt. No application source changes are
included in this follow-up.

Current original gate coverage is three of nine with scoped reuse: two English
compact iPhone cases at 8c (the changed QuadrantCell is only constructed by the
regular root) and the fresh English iPad navigation case at f970. The old English
iPad provider receipt is excluded pending a fresh run. The twelve qualified
historical cases remain conditional on completing the current host/navigation
gates; this is not yet a 21/21 claim.

## Native safe-area host candidate after the main Workspace regression

Asana child: https://app.asana.com/0/0/1221243606458071
The original main Workspace case at exact40263a7 failed in job job_53aac22dcd88:
116.777 seconds for the test,151.08 seconds total, exit65. The failing original
guard requires a whole visible native Board card before ordinary scrolling.
Graph/editor and real table completion worked before this failure; the entire
Workspace case did not pass. Raw log SHA-256:
571bff5b9bf45dbb9aa716ffc3465dc6cad72a9ea3f95bbfb5718ebf7589f84c.
Receipt SHA-256:
33bf9d3602add9c9d4b20a52d205edfa6789b720a960ad59ff7cab22c238b1d9.

Measured original horizontal picker: y152, height124, selected button height36.
The extra88 points exactly match the floating clearance and appear as an empty
band before the search row at y295. The Board column measured303.5pt high, with
a279.5pt test viewport; after a real76pt swipe, no whole card was visible for
the next original scroll step. Full xcresult, original failure recording,
frame115, and AX/coordinate observations remain under
.native-validation/main-workspace-ipad-en-40263a7*.

The new host candidate replaces the global scroll-content margin with the
native measured safeAreaPadding. Toolbar adds0; floating and quick modes retain
their actual measured height plus existing placement padding and16pt clearance.
QuadrantCell is restored byte-for-byte to its original8c source: no compensating
child margin remains. SDK534 and TaskVisualizationKit086 remain unchanged.

This is a pending candidate, not an accepted fix. The unchanged main Workspace
test, Matrix three-mode center/last-card/full-viewport assertions, and compact
Browse original three-mode clearance must pass before wider source acceptance.
All previous402 passes remain historical evidence and are not blindly relabeled
as passes on this new product source.

Native API references:
https://developer.apple.com/documentation/swiftui/view/safeareapadding(_:_:)
https://developer.apple.com/videos/play/wwdc2023/10159/
Apple describes safe-area padding as preserving the scroll viewport while its
content resolves the safe area into margins. Actual viewport assertions decide
whether this host composition meets that behavior.


### 73b24e2 first strict host gate — partial result, source not accepted

Managed job job_881440f1a2ee ended exit65: original main Workspace test passed248.875s, strict three-mode Matrix test failed only the toolbar editor-open assertion. The horizontal Workspace picker measured36pt rather than124pt, exactly eliminating the inherited88pt band. Main Workspace preserved original canonical completion/drag/readback, Timeline date clear, Network pan/fit/editor, dependencies and ordinary-scroll/no-reorder assertions.

All three Matrix modes had real card frame[346,503.5,397,116.5] and decoded genuine display-center tap(544.5,561.75). Floating and quick opened real editors and passed final-card/full-viewport assertions; toolbar stayed on Matrix. No acceptance claim, assertion relaxation or generic touch-routing diagnosis. LogSHA25673cf0fa8e03eba84e5d25dd585932246f4d6478f6360ed356e68be8ab41e34b5; receiptSHA25636af06a39ec1e44b1fc8dfc83b53de88b1c603aebf3509f299c89b8d77d6e1c3.

A temporary opt-in DEBUG-only native window hitTest trace samples that proven center and records only native classes, geometry, scroll insets and presentation ownership. It changes no input handler/layout, injects no actions, and does not alter any assertion/deadline. Compare zero outer safe-area padding and removal of the f970 inner content-margin reset as independent source differences. Remove the diagnostic before final acceptance.


### Temporary native ownership trace — no production correction inferred

Diagnostic914f0f550012b95a3214d91165eed7ea3b99d4d8 signed build passed (job_424ee67d6722). The first trace runner job_8a4ab55a897e stopped before XCTest because get_app_container cannot query a Shutdown simulator; no test ran. Ownership-checked boot then job_8fda4d9c8bb0 passed the unchanged strict three-mode Matrix test144.145s,0skip. LogSHA256ef19ffb38e11599ef62c7eb45d5fc9ac9de80686536bddd18366ac48b5302ed0.

All modes injected the same real center(544.5,561.75). Immediately before each tap, native hitTest reached PlatformGroupContainer then the bounded HostingScrollView; adjustedContentInset[0,0,0,0], identical geometry, no drag/deceleration and no presented controller. After each event the original editor presentation began. Native trace files were matched to the exact three XCTest event PIDs and copied with hash readback; the original collection attempt used the old app-data container and its empty receipt is retained beside the recovery receipt.

This diagnostic pass does not explain away the original73 toolbar failure. The read-only probe may affect timing, and the two source changes remain independent. Remove all trace code and the test launch flag, restore App/GSDHanlinRootHost.swift and GSDCloudReleaseUITests.swift byte-for-byte from73, then perform a bounded uninstrumented reproducibility gate. All original assertions remain unchanged; no tap retry, alternate handler, delay or layout workaround is introduced.


### Compact Browse requires clearance inside its original navigation boundary

Current04844ccd1b9f3a02618eb6cedcd1f35b14adf570 signed build restores exact73 application/test source; generated binary/AppIntents/signature bytes differ after recompilation, so no binary identity was claimed. Source/compile/locked SDK and Kit verification is recorded in source-equivalence-73b24e2-04844cc.json, SHA25627f90eade3ecc9b71fd586bcaa6962de8d28f5f0fa9919dabe1c018e2f484b91. The original canonical SDK installer --check passes, including its two intentionally generated profile manifests; no original SDK source changes.

Fixed two-iteration Matrix reproducibility job_30f556d4b5bb failed overall: iteration1 failed in quickComposer, iteration2 passed all3 modes. No retry-on-failure or run-until-success was enabled. LogSHA2560547284373b167dd9fe458ad79986b39556f9e08ede279846a5e529a520cd5d5. The mode varies, so no toolbar-zero-padding correction is inferred. The tracked2026-11-15 lesson records undiagnosed startup-dependent deaf Matrix cards on both original main and branch; it is historical context, not proof of the same cause.

Fresh HEiPhone job_8a68e5405829 finished2 PASS/1 FAIL: original provider04 passed75.453s with both real tools, and original launcher/draft/all3 final-row checks passed97.874s. Original nav01 failed after four real Browse swipes: the Recurring row still intersects the floating launcher. Its localized count and hittability assertions passed. LogSHA25684964ca6ef00b62434870bc44957ba8cba285132859d3d100624b8eab4775010. Failure screenshot753622E5-C97E-4971-9321-9FF4E1CD52D0.png and the full raw bundle are preserved. Exact numeric row bounds were not attached by this old failure; no values are invented. The final Ready row can be below the overlay while Recurring intersects its upper edge, so last-row-only acceptance is insufficient.

The narrow followup leaves native root safe-area behavior and original Workspace/Matrix code unchanged. It forwards the already measured launcher clearance as an optional environment value, consumed only by SmartViewListView\'s original List inside its NavigationStack. Native contentMargins extends scroll content without shrinking the viewport. Toolbar uses nil and retains system defaults. No global content margin or shared SDK/Kit patch is added. Existing all3 launcher acceptance is strengthened with real Recurring-row label/hittability/non-intersection assertions and exact native-frame attachments; all final-row/real-route/full-viewport assertions remain. Candidate acceptance is pending.


The scoped consumer is SmartViewListView, constructed only by the compact root Browse tab. The regular sidebar constructs SmartViewRow separately and never reads gsdHanlinListBottomClearance, so it gains no duplicate inset. A resized iPad entering compact layout follows the same original Browse navigation path and the root\'s measured compact clearance. All3 launcher tests retain exact native rectangles for both Recurring and final Ready rows, and use those same captured rectangles for non-intersection/full-viewport assertions. No swipe bound, expected label, real-route assertion or timeout is relaxed.
