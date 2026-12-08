# Stable original Flow canvas candidate — 2026-12-08

This candidate changes only the three existing TaskVisualizationKit pins from
392a47c829c2bf1e64b98d44ddbfa0cb74bfcaf3 to
0c7bb1da9bf616249b66cce8d75539dcc95fecb4. GSD application code, the original
Flow test file, and Hanlin SDK53492f1 remain unchanged from GSD2a25.

## Observed defect and original-component correction

Original Flow job5922119eb58d failed after opening the real finance task and
cancelling its original editor. Initial Controls/MiniMap containment and the
full-canvas assertion passed. Canvas height then changed from531 to454 points.
Retained original frames show an unselected instruction footer before opening,
then a selected node and the original two-row selection actions after cancel.

SwiftFlow's original parent simultaneous tap selects the node while the child
Open action presents the task editor. The original vertical stack consumed the
larger footer's height from the canvas. Kit0c7 preserves that selection, every
original action, and SwiftFlow's original gestures. It overlays the same measured
footer on the full canvas; the existing geometry helper independently avoids the
actual footer and host launcher rectangles. There is no selection reset, fixed
empty reservation, alternate renderer, or change to native test assertions.

## Evidence and remaining gates

Original native receipt: ddcc96652fd7ba5baf124e2a6124c6192cbd3b2dd43cd84ff393c626364faf1b.
Source/video causal proof: ca0bd0fd1645ee27e4933eacc12a892c79b7b69ee3bcbbef8ddc8b844698b106.
Kit publication/readback: 48a4c15221094343cf0d098c0a9d92e7c7732892e6732fc0c08e3597fdd1fa6d.

At this source-preparation milestone, the exact full-Kit fourteen-case unit
qualification, signed app build, and unchanged original Flow native case are
pending. The eleven existing helper tests are preserved and three targeted
multi-obstruction cases are added. No new full-suite/native acceptance or
release is claimed. All earlier failures and immutable signed Products remain
retained. Root owns integration and release.
