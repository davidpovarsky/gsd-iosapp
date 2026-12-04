# Calendar native persistence acceptance

## Scope

`GSDCalendarPersistenceUITests/testCalendarLiveTaskActionsAndPreferencesSurviveColdRelaunch`
is a new product acceptance case for the Calendar display within the shared Timeline.
It does not invoke the existing Board/Timeline persistence case or the broader native
acceptance matrix. The app, original TaskStore, SQLite repositories, Hanlin SDK and
shared visualization package are unchanged by this test source.

The source baseline is `a7814f5cdb8f31735aa83d98ef22929f31284e5a`, with
TaskVisualizationKit `e30a1bc6eb6f1b82009d6f6f87a86ab9038ee082` and the original
Hanlin SDK `d65bb9a3c69bd78b0ed4da7279029019ea66726a`. Each eventual execution
must bind the exact test-source successor, generated project, consumed inputs and
built app/test bundles separately. This document defines the gate; it is not a
record of a passing runtime result.

## Native actions and persistence

The test launches the ordinary app on a new, caller-owned Simulator without any
`--demo-` argument or in-memory fixture. It uses the normal create editor and
shared date sheet to create three uniquely titled tasks with due dates. It reads
their actual task IDs from the native workspace controls and retains those IDs
throughout the run.

The method then checks these connected behaviors:

1. Calendar month mode shows the same task IDs and titles in the selected day's
   agenda. Day controls expose a date, task count, selection and usable touch height.
2. Selecting an agenda task opens the same-ID inspector. Cancelling a due-date
   removal leaves the entire canonical task and outbox state unchanged.
3. Saving that removal through the Calendar inspector changes the real task row and
   its queued `update` payload. The task leaves the scheduled agenda, and the
   canonical editor reloads its nil due date.
4. Completing another task through the Calendar inspector changes that task's real
   row and queued `update` payload, while the untouched task remains unchanged.
   The agenda exposes the completed state through its accessibility label.
5. Month/week choices, previous/next navigation and a native empty-day selection
   preserve the selected date across workspace tab navigation.
6. After actual process termination and relaunch, choosing the Timeline tab restores
   its Calendar mode, week range and selected day without reselecting those settings.
   The canonical editor/table and SQLite state retain the date and completion writes.

Control targeting uses one tap() on the original native switch after the same
bounded enabled, hittable and stable visible-frame check used by the separate
input diagnostic. The opposite initial value and changed native value remain
required before Save or Cancel. Pre/post PNGs and accessibility trees are retained.
The outer failure handler captures evidence before recording an XCTest failure.
After a Calendar write, the test closes the same-ID task inspector using its
existing native Close action and waits for that pane to disappear before checking
the agenda. Every agenda visibility, identity and persisted-state assertion remains
required.

The date coverage is explicit: nil-to-current-date Save during creation,
existing-date-to-nil Cancel and Save from Calendar, and cold reload of the saved
value. This case does not establish arbitrary date-picker date selection or a
planned/start-date field.

## Independent read-only checkpoints

Six ordered, unique-nonce checkpoints are required:

| Phase | Required evidence |
| --- | --- |
| `seeded` | Exactly the three UI-created IDs, ordinary task rows, nonnil due dates and their original create/update envelopes. |
| `date-cancelled` | Complete task/outbox/schema digests equal the seeded checkpoint. |
| `date-cleared` | Only the selected task's due-date fields and timestamp change; its new update payload reflects the nil date. |
| `completed` | Only the second task's completion fields and timestamp change; its update payload reflects completion. |
| `presentation` | Complete canonical task/outbox/schema digests remain equal to the committed state. |
| `reopened` | The same complete digests remain equal after process-cold reopen. |

The controller reuses the original read-only SQLite module, SHA256
`05b6e29327ccab69b2d41b6e54d79b7dcaac84248936d4149ccd2903f93f4b81`,
and the original digest/append-only helpers, SHA256
`eb8c55f171689676d43cf30993f614a122038300addde32a1eb3d0dbee1d6999`.
The original two-phase presentation observer is not changed. A separately named
Calendar observer adds the six-phase checks around the same reader.

Every request and acknowledgment binds the exact source SHA, owned Simulator,
phase, fresh nonce and all three IDs. The reader resolves the app's real group
container through `simctl`, opens the actual `gsd.sqlite` with `mode=ro` and
`query_only`, and captures all columns in a consistent read transaction. Original
logical snapshots, their hashes, requests and acknowledgments are retained. The
controller issues no SQL writes and does not seed tasks, set preferences or modify
the app's state.

The assertion uses actual changed `syncQueue` envelopes and their decoded original
Task payloads, rather than assuming queue count growth. Unrelated task rows and
their queued records must remain equal. Archive/trash and schema digests must not
change. The controller independently revalidates all six transitions before
acceptance.

## Four separate configurations

| Configuration | Orientation | Language / locale |
| --- | --- | --- |
| iPhone | Portrait | English / en_US |
| iPhone | Portrait | Hebrew / he_IL |
| iPad | Landscape | English / en_US |
| iPad | Landscape | Hebrew / he_IL |

Each configuration requires its own newly created device and append-only evidence
directory. Run only the new method, with test parallelization disabled. Preserve
untouched original PNGs, the accessibility tree, the test log, the xcresult and
the SQLite checkpoint receipts. A profile passes only when the actual XCTest
method passes, every ordered check is present, all database validations pass, and
the consumed source/products match their recorded hashes.

Build the existing `GSDScreenshots` scheme using the original project generator
and original ad-hoc Simulator test signing. Add the file to the generated project
through XcodeGen, not a manual project edit. A source/cache handoff and a fresh
device/resource check precede execution. This file's existence, a compile, a
screenshot alone or a mocked observation cannot count as native acceptance.

The harness requires `GSD_SYSTEM_SURFACE_FRESH_SIMULATOR`,
`GSD_SYSTEM_SURFACE_APP_SOURCE`, `GSD_SYSTEM_SURFACE_SIMULATOR_UDID`,
`GSD_SYSTEM_SURFACE_ARTIFACTS`, `GSD_TEST_LANGUAGE` and
`GSD_CALENDAR_DEVICE_FAMILY`. Missing ownership/source/configuration data fails
the test; it does not silently skip or fall back to a demo.

## Deliberate product boundary

GSD's current Task model persists a due date but has no canonical planned/start-date
field or corresponding Store mutation. Its workspace deliberately leaves
`allowsPlannedDate` false and rejects `setPlannedDate`. The due-date test must not
be described as start/end scheduling acceptance. Adding a real start/planned date
requires the model, persistence, Store and wire contract owners to implement that
product feature.

This case also does not establish dependency/cycle/Undo behavior, physical-device
or VoiceOver acceptance, multiple windows, release readiness, or the original
RICH and full native matrices. Those retain their own evidence and ownership.


## Separate date-control diagnostic

testDateSwitchInputDiagnosticCancelsWithoutWriting is a separately selected
English phone diagnostic. It creates one ordinary task through the original
editor, then captures a read-only database baseline before opening the date sheet.
It uses one native switch tap() after a stable visible-frame check. Only if the
fresh outer/native switch values remain off and no picker appears does it perform
one actual thumb drag. Both interactions retain original PNGs, accessibility
trees, live values and their timestamps; the controller also retains original
XCTest log and any event artifacts retained by the original generated result.

The diagnostic always uses Cancel and requires complete original task, outbox,
archive, trash and schema digests to match the baseline. It performs no date Save.
Its classification can report that either or both inputs failed. A passing
diagnostic means the observation and Cancel/no-write checks completed; it does not
establish Calendar acceptance or replace any assertion in the full workflow.

## Completion control diagnostic

A separate phone English diagnostic creates one ordinary task through the original editor, saves its due date through the shared date sheet, and captures an original read-only SQLite baseline. It records the global and same-ID inspector query counts, native enabled/hittable flags, target/app/TabBar frames, and the exact full-workflow viewport before asserting readiness. A second bounded readiness observation is retained before any completion tap.

Only when those native readiness conditions pass does the diagnostic call the original completion button once, require its Reopen label, and verify the original task row plus update outbox. A readiness failure retains the measurements and performs no completion tap. There is no coordinate fallback, product change, or full Calendar acceptance claim; the existing full workflow and date-control diagnostic remain unchanged.
