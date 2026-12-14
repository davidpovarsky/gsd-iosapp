# GSD margins / Matrix source review — 2026-12-14

## Disposition

Task [1221243606458071](https://app.asana.com/0/0/1221243606458071/f)
remains open. This bounded read-only review found no new, demonstrated
source-level deviation from the original launcher placement contract that
justifies another product patch. No product or test code changed and no native
UI scenario was rerun.

The live integration branch was rechecked at 00:33 UTC:
`183f649b0ed3238f5d9472e5c960033627ed32d5`. The editor delivery branch
`c31fb2a79af64e707df73c00febec4a4f44e3e88` retains the same margin/Matrix
source. Its separate editor-admission changes do not establish Matrix acceptance.

## Current host and library contract

The historical 40263a7 failure attributed 88 points of extra height in the
Workspace mode picker to a root contentMargins modifier. Current
GSDHanlinRootHost has no root contentMargins modifier. It uses safeAreaPadding
and exposes explicit host geometry to the original containers.

| Style | Placement in current host | Bottom clearance | Overlay exclusion |
| --- | --- | --- | --- |
| toolbarCapsule | Original HanlinLauncher in native top-bar ToolbarItem | 0; explicit list clearance is nil | nil |
| floatingCapsule | Original HanlinLauncher in a bottom-trailing overlay | Measured height + compact 100 / regular 24 + 16 | Actual finite global frame while launcher is shown |
| quickComposer | Same original overlay path, including measured expanded height | Same measured formula | Actual finite global frame while launcher is shown |

The original SDK53492f1 HanlinLauncher documents that placement belongs to the
host: native ToolbarItem for toolbar, overlay or safe-area inset for floating and
quick. It retains identity while concealed and disables hit testing and
accessibility when showsLauncher is false. GSD uses these original components.

The host's safe-area clearance remains style-based while a conversation surface
is open; its overlay exclusion is visibility-based. The SDK contract does not
itself require that host clearance to be removed. This source observation is not
a proven layout defect and was not changed speculatively.

SmartViewListView applies its explicit bottom content margin only to its own
native List. Dashboard similarly computes a local scroll-content extent from
measured host geometry. The original Kit0c7 mode picker remains a horizontal
ScrollView, and Board receives the original workspace projection/action API.
GSD does not directly apply a content margin to either nested control.

Flow receives the optional global exclusion rectangle and original footer
reporter. Footer reports are associated with the captured presentation generation
and retired on disappearance. Dashboard is the only current content-anchor
reporter. The geometry helper lifts the original launcher for actual collisions
without feeding that lift back into its measured scroll extent.

## Historical comparison

The following blobs are byte-identical between the clean Matrix failure source
`ee202cebb21f7307bd33507ac2e260d76af9b082` and live integration183f649:

| File | Git blob |
| --- | --- |
| App/Matrix/QuadrantCell.swift | d48507439e20ba399dadee3a13096d294651e94f |
| App/Matrix/MatrixGridView.swift | fda9d76f615a82e9b967139a3429f2b6f3e37faa |
| App/Browse/SmartViewListView.swift | 087fac651d3125aa60281d2e7fa01585e3aebc45 |

QuadrantCell retains the original ScrollView, natural-height card row, tap,
drag, context menu and native swipe-action arrangement. MatrixGridView retains
its original pinned-row calculation and swipeActionsContainer.

GSDHanlinRootHost is different: its later changes add footer/content collision
reporting, RTL/pixel-aware placement and an overlay GeometryReader. The unchanged
card blobs do not make an ee202ce UI receipt an acceptance result for183f649.

The task's retained native evidence records failures moving between launcher
styles across repetitions. Its diagnostic logging candidate changed timing and
passed, while the clean source still failed. The post-deadline menu diagnostic
also failed to open the menu in three original failed card cases. The retained
coordinates match the visible, hittable original controls. These observations
do not identify a particular recognizer or prove a margin cause.

Accordingly, no extra padding, gesture wrapper, delay, retry or weakened
assertion was introduced in this review.

## Inputs checked

- Hanlin SDK lock:53492f1a3bdc837e8d507968326e5e803566cf4b.
- TaskVisualizationKit pin:0c7bb1da9bf616249b66cce8d75539dcc95fecb4.
- HanlinLauncher.swift SHA256:
  `66a0cc94282d95f57716d819fab54397789db0fda73eefa333acc4ffe59fdc0f`.
- Kit TaskWorkspaceView.swift SHA256:
  `49b48915c1d38b0bbe78a849a79bc9fe5a2d1c006b70ff11795b5560b21689f6`.
- GSDHanlinRootHost.swift SHA256:
  `defdeddaac7c4892f804a4a43e812d7fa8814cee046275ac774b91cc3de5f4bf`.
- GSDHanlinLauncherPlacement.swift SHA256:
  `47c349c21c51e254ec912571f7f3bca4155a9f4cf29b064d4571eb85f6e29017`.

Only existing source, retained task evidence and current Git refs were read.

## Next acceptance and custody

The original full Workspace completion/scroll/editor scenario and
GSDCloudReleaseUITests.testMatrixCardCenterOpensEditorWithOriginalLauncherStyles
remain the appropriate native acceptance gates. Preserve their real card
actions, last-card scrolling, three launcher styles and assertions. Browse's
last-row/navigation acceptance and the affected host scenarios also remain
required. A future run needs its exact source/build/install binding; this review
adds no native, full-app or release PASS.

The owned GCP root
`/mnt/development/projects/gsd-lorvex-v4-3f14851c/dan-gsd` has a .storage-pin,
SHA256`5e7413835b24afd0edbd2fad11038986890a18691e431409bdba05503e4bcdd5`.

The owned Mac1 root
`/Users/m1/builds/gsd-editor-admission-dan-3f14851c` has a .storage-pin,
SHA256`e47200e16816db19999bfc711293bc38d04b0e6b24610ef09d2d5a95fe6e8589`.
At00:35:03UTC both owned test process groups36792/38619 remained absent and the
Mac source checkout was clean at2e5f37ec. The markers protect retained source and
evidence; they do not claim a continuing worker or future allocation.
