# Original MiniMap native acceptance - c301f032

## Change and ownership

Root added one standalone XCTest file on an isolated branch from
13f050ff901a644dcc35d17f8044cc386720acdf. The existing product, original
Flow and gesture tests, Hanlin SDK and dependency locks are unchanged.
The original native owner continues the existing acceptance matrix in
its separate runtime workspace.

The test physically drags the existing SwiftFlow MiniMap and measures
three or more common, actually hittable task witnesses. It requires a
common opposite horizontal translation, unchanged zoom and pair
distances, original task IDs/titles/status, and the canonical editor
for a transformed task. All three original launcher styles are checked.
The 12pt/20pt source-bound paddings locate a touch only; observed task
geometry supplies the independent movement oracle.

## Verification and limits

- Final test file SHA-256:
  6cbefe13a55c4064492859ca79d0a662dd77c2e29a706777311774b6f94012b0.
- Linux Swift 6.4.3 frontend parse exited zero with no diagnostics;
  source-preservation receipt SHA-256:
  825c4deff2e19ac12938c464350349f4ccd59f53e03fe81674e4d3dc1a2f3008.
- Independent full source review: agent-gsd-native-c301f032, using the
  exact SwiftFlow b8d018fbe8a7e154bbdc4aaab0dbacfae97ec280 MiniMap,
  TaskVisualizationKit 0c7 accessibility geometry and original host
  layout. No source-review blocker found.
- Original Flow file remains
  189fcdcbba007a45f361eab4f01a85bebe9d53eed4f9db7736b0e509367224cf;
  original gesture file remains
  d63eb1659f0b3b2c06092225c4a0eca7ba7f6943cb3af9224f09a5c16df22102.
- Apple compilation, native execution and per-profile results remain
  pending. Syntax and review are not native acceptance.
- This fixture makes no disk-persistence, fresh-device or personal
  ChatGPT account claim. The driver must separately bind actual source,
  installed products, owned simulator, lifecycle and evidence custody.

## Next execution

Compile this additive test in a new managed source/build namespace after
resource coordination. Preserve the original 13f runtime while its
existing matrix finishes. Run the new selector on the unchanged
product and retain any genuine failure. Implement real window coverage
separately: the existing Catalyst DemoWindow hook changes actual
UIWindowScene size restrictions, but existing screenshot tests do not
qualify MiniMap/launcher geometry during a measured resize.

## Actual Catalyst window acceptance added

The separate Catalyst-only test is
ScreenshotTests/GSDWindowResizeNativeAcceptanceUITests.swift, SHA-256
b892807829be2c1753f4df2b8f6c246c174b0f19944fc772752d6e46ed66d064.
It uses the existing isolated --demo-seed and --demo-window paths,
measures real window width changes, retains an original editor title and
multiline description across both size transitions, explicitly discards
the dirty draft, and checks original Flow/launcher geometry and task
identities without renavigation. All three original launcher styles are
covered in the selected English or Hebrew profile.

Linux Swift 6.4.3 frontend parsing, both with the host target and the
explicit arm64-apple-ios17.0-macabi target, completed with zero diagnostics;
source receipt bcdb81d5d2191c8a96d3230843dd480cac653d63ba10b139acdb6eeedd4459d1.
Independent full source review by agent-gsd-native-c301f032 is CLEAR:
4c0903f297527c6087ae794590ff55b97f0b03c7d0cc5769cc85484f38eb5573.
The reviewer checked original window/editor/menu/localization code and
actual Xcode 27 XCUIAutomation declarations for Catalyst click/typeKey.

These are source-only results. The actual multiline accessibility
classification, sheet/root retention, Apple compilation and native
execution remain pending. Catalyst requires a separate managed build and
runtime from the iOS MiniMap runner. This class is absent on iOS rather
than producing synthetic platform skips. It does not claim iPad window
gestures, disk persistence or personal account acceptance. Existing
RefreshBaseline and all original acceptance selectors are unchanged.
