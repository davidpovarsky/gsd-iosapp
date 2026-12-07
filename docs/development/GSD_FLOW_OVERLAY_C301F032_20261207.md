# GSD original Flow controls and Hanlin launcher

## Observed defect and scope

The retained 73b24e28fba6c4fd5698e389d3c72a679a5b5f53 iPad English Flow screenshot shows the original Hanlin floating capsule covering part of the original Flow MiniMap. This is a visible control-overlap defect. It is not evidence of an opaque AI footer or a newly executed test on c1.

The c1 host still applies measured safe-area padding to the adaptive navigation root and gives the compact Browse List its own optional scroll-content clearance. SwiftUI safe-area padding alters safe-area insets; its presence alone does not prove a painted strip or a reduced canvas. The original SDK launcher is an overlay whose placement belongs to its host. No permanent opaque AI bar was found in this source audit.

A separate retained Network hierarchy places the original **disabled** Open task control at (1118,727.5,82,58) and the floating Hanlin launcher at (1047,742,145,48), a 74-by-43.5-point intersection. No task was selected. This establishes a geometry risk for later selected-footer qualification, not an observed failed enabled action. The original stable two-line selection footer and its camera-stability assertions remain intact.

## Product candidate

The isolated fix/gsd-flow-overlay-c301f032 branch is based on c1f22f0d49011a009e05d97b2137f29ee5c638bb. It pins original TaskVisualizationKit 3059eb394d5c24594a203bd8fd09d61d34796fcf, which descends from the previous 086ab8a11a446b5db8f0515c0a54a4fc77119fa8. The exact Kit branch was published by the root integration owner.

GSD now measures the original launcher's physical global frame. A scoped environment value carries that frame only while the original controller reports a visible, non-toolbar launcher. The existing GSD workspace passes it to TaskWorkspaceView(graphBottomOverlayExclusionFrame:). The original Kit measures and moves its own Controls and MiniMap only when they intersect that frame; the canvas keeps its original bounds. Physical global coordinates also cover a launcher placed on the opposite side by RTL layout.

The original safe-area padding, compact Browse List clearance, SDK controller, toolbar, chat presentation, state identity, task IDs and mutation callbacks are preserved. No shared SDK/Kit file or Network footer is edited.

## Verification status and remaining gate

XcodeGen generation, pinned original SDK installation/check and whitespace validation passed. The generated Xcode project changes only the Kit revision. Every other resolved dependency is unchanged. The complete perform implementation and the original compact Browse List are byte-identical to c1.

The added native scenario testOriginalFlowControlsAvoidHanlinLauncherAcrossStyles launches each of the three original styles, checks measured Controls/MiniMap containment and non-overlap, requires the full Flow canvas behind floating launchers, and opens the real demo-finance task through the original Fit/Flow/editor path. It retains geometry and screenshots. It has **not run**. The existing canonical Workspace mutation/Board/Timeline/Network/dependency test is unchanged.

A signed build and native iPhone/iPad English/Hebrew qualification remain required. The Matrix event diagnostic remains in its separate frozen 1ad source and Products. No diagnostic result, older cumulative 21-case receipt, or prior app release is claimed as current acceptance of this candidate.

## Evidence

GSD_FLOW_OVERLAY_SOURCE_REVIEW_C301F032_20261207.json contains the retained image/hierarchy hashes, source bindings, exact geometry and qualified limits. Raw copies are retained in the isolated worktree's .native-validation/flow-overlay-source-review/ as well as the original source evidence folder.

Primary API references used by the source review:

- https://developer.apple.com/documentation/swiftui/view/safeareapadding(_:_:)
- https://developer.apple.com/videos/play/wwdc2023/10159/

These API references explain safe-area behavior; the actual product-overlap finding comes from the retained native screenshot and source-bound hierarchy.
