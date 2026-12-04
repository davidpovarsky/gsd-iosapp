# GSD live task visual dashboard

## Goal

Keep the existing Hanlin task dashboard current after edits in any app surface, and let users open each bucket's actual tasks in the original shared workspace. Preserve surviving tasks when reopening a saved workspace after one selected task is deleted.

## Source and ownership

The public branch starts at 8c6a64423cdc04e18aa196c2798d3773d55f1806, whose source tree equals the tested local de7692b2d62f76f5c5df89080893c06e85307906 base. Store, schema, cloud, original SDK, acceptance fixtures and release lanes stay with their current owners. This patch owns only the dashboard projection, consumer display, workspace-request restoration and new focused adapter tests.

## Behavior

- Reuse the current get_dashboard calculation, with one shared typed projection for the tool and display.
- Observe TaskStore.tasks for current values; a provider result requests the view but never becomes a second task store.
- Bucket navigation uses current canonical IDs and existing workspace actions.
- Restore a partially deleted selection without recreating missing tasks. An all-missing explicit selection remains unavailable; nil and intentional empty selection retain their original meaning.
- No new task engine, persistence layer, upstream edit, or AI request is needed for refresh.

## Acceptance

1. Show a dashboard through the original agent and tool pipeline, mutate task completion and Saved placement, and verify metrics update without another provider call.
2. Reopen partially deleted selection and verify surviving tasks are editable and missing tasks remain absent.
3. Verify exact existing metric semantics and every bucket-to-task mapping.
4. Run only new and affected adapter tests; native product acceptance and release remain separate.

## Progress

The first two regression cases compiled against unchanged de769 production: two tests failed on ten expected behavioral assertions. With 2344314, all thirteen focused cases passed on Mac2 with the original d65 Hanlin SDK: four new dashboard tests, eight original workspace cases and the original all-missing restoration case. The original native UI and release lane was not rerun. App consumer compilation remains a separate gate.

## Calendar consumer follow-up

The shared Kit 402f7c adds calendarPresentation to TaskWorkspacePresentationState. The current GSD preference validator reconstructs that state without forwarding the new value. The new acceptance fixture compiles the exact production preference file with the original shared package, and checks calendar reopen, live bindings with account isolation, legacy defaults and date normalization. Only this additive forwarding and the coordinated dependency adoption are in scope. No task date, database or account service is changed.

## Calendar fixture evidence and reproduction

The three calendar cases compiled against the unchanged GSD preference file and
the actual shared Kit 402f7c. They failed on nine lost-state assertions. Forwarding
the calendar value through the shared initializer in 1806311 made all three pass.
This also retains the existing Board and Timeline values, defaults old records,
normalizes invalid dates, and rejects a calendar write from a stale account lease.

Use a new macOS 26 Swift package with tools version 6.2. Its
GSDWorkspaceCalendarConsumer library target must compile an exact copy of
App/Workspace/GSDTaskWorkspacePresentationStore.swift and depend on the original
TaskVisualizationKit product at 402f7c1187fb9c9c3db26050c6a7272628e91a96.
Its test target compiles Acceptance/GSDWorkspaceCalendarPreferencesTests.swift.
Use an independent scratch directory and run:

```sh
swift test --package-path "$FIXTURE_PACKAGE" --scratch-path "$FIXTURE_BUILD" \
  --jobs 1 --filter GSDWorkspaceCalendarPreferencesTests
```

The fixture uses a fresh owned UserDefaults suite per test, removes only that
suite, and compares a new preference-store instance against the persisted state.
It does not claim process-cold UI acceptance or actual account-service execution.

## Dependency adoption

The consumer uses Kit 402f7c, with all other resolved remote dependencies
unchanged. The original XcodeGen generator also synchronized the already-declared
GSDWatch AppIntents framework dependency into the generated project. No Watch
source, signing identity, build number, Info.plist or original SDK was changed.
