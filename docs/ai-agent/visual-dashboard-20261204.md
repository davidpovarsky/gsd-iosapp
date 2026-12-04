# GSD live task visual dashboard

## Goal

Keep the existing Hanlin task dashboard current after edits in any app surface, and let users open each bucket's actual tasks in the original shared workspace. Preserve surviving tasks when reopening a saved workspace after one selected task is deleted.

## Source and ownership

The isolated source starts at de7692b2d62f76f5c5df89080893c06e85307906. Store, schema, cloud, original SDK, acceptance fixtures and release lanes stay with their current owners. This patch owns only the dashboard projection, consumer display, workspace-request restoration and new focused adapter tests.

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
