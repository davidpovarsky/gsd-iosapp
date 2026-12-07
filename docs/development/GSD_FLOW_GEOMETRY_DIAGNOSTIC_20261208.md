# Original Flow geometry propagation diagnostic

Owner: root, conv-c301f03200624144b2dfbfffdd80bc58. Authorized under the user's continuous completion request. This is an isolated diagnostic source, not a delivery candidate or a product fix.

## Goal and evidence

Clean ee202ce original Flow test job5b0a2d055edc failed 0/1. Receipt cf2ca8440220dbe0a5c77d0e4c32674fb0b64e137c282df82c29b195d8e4b5dc preserves the original ten-second predicate, 1,150-second outer bound and all exports. Original video frame4503704 shows MiniMap/Hanlin overlap. The six accepted Kit geometry tests establish arithmetic only. They do not establish actual frame delivery across NavigationSplitView/NavigationStack.

## Bounded coordinated diagnostic

The opt-in TASK_WORKSPACE_FLOW_GEOMETRY_TRACE=1 flag is set only in the existing original Flow UI test. DEBUG-only trace emits at most 200 records per module/process, with PID, monotonic uptime, original frame values and calculated insets. It records the root launcher and exclusion, Workspace environment delivery, Kit canvas, original control frames and actual inset. It collects no task contents, credentials or account identifiers. Logger counters are not observable UI state.

The original layout, math, preference values, engine, callbacks, IDs, test loop, actions, assertions and time bounds remain unchanged. No replacement controls or forced inset are introduced. All original UI assertions must still execute; even a pass on this diagnostic build is not clean shipping acceptance. A failed predicate plus actual trace will determine the next causal fix. Zero traces is an incomplete diagnostic, not evidence of a nil frame.

## Verification and resumption

- Source diff and peer review first, then signed build-for-testing with exact SDK53492f1 and a separately committed diagnostic Kit pin.
- One original Flow method on an owned iPad after measured resource and process-headroom admission. No duplicate native run.
- Export original result, diagnostics and app stdout; bind source and runtime hashes and observed frame chronology.
- Preserve the clean ee baseline and prior 21 scenarios/two 1804-test runs with their original source scopes. Do not rerun unchanged arithmetic tests for this logging-only change.
- Remove diagnostic-only instrumentation before accepting any eventual product fix for final integration.
