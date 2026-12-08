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
