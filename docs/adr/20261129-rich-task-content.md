# Original Hanlin documents in task content

Date:2026-11-29. Status:Accepted under the owner’s implementation request.

The user needs rich task and reminder bodies, beyond the existing collection visualizations. GSDModel must remain independent from rendering frameworks, and existing descriptions/backups/sync clients must remain usable.

Store the original SDK’s versioned document JSON as optional opaque richContent on Task. Keep description as a short readable fallback. The SDK remains the sole parser, renderer, editor, catalog and state model. The host adapter creates stable identity and validates action authority against the current canonical task. SQLite and backup retain the raw document, including unsupported versions, without decoding it.

The local migration adds a nullable text column to active/archive/trash tables without a backfill. Wire rich_content absent preserves unknown content, empty clears, and a nonempty string is the SDK JSON. Push obtains content plus fallback from the current row, and editor merge changes them as a pair. Notification text uses description; its validated tap opens the same task content.

This preserves offline use, previous notes and original SDK updates without introducing a second renderer or task database. A copied/recurring task receives an independently persisted SDK state identity when presented. Unsupported documents keep their raw bytes and show fallback text; explicit replacement uses the current SDK.

## Final authoring and interaction contract

The root `HanlinSDK.lock.json` pins the original Hanlin SDK and its canonical eight-product profile. `updatingSnapshot(document.snapshot)` normalizes the original SDK readable projection before encoding and the 600-UTF16 notification fallback. Full readable text remains in the document and is searchable through the original decoder. The model/store retain opaque raw documents without an SDK dependency.

AI authoring preserves component state by default; `reset_state` (`rich_reset_state` on create/update) explicitly replaces it. Unsupported documents require explicit clear before replacement. An explicit description supplied alongside rich source must equal the final projected short fallback. Approval copy distinguishes preserving values, resetting values, and removing rich content.

The editor uses the original Hanlin renderer and friendly template editor. GSD owns complete-document draft undo/redo and the canonical Save boundary. Original EditableTable Save Changes commits into the SDK snapshot; its exact local event is acknowledged after identity/part validation, without creating or mutating canonical tasks. Scoped task actions remain limited to save_content, complete, reopen, mark_urgent, snooze_1h, start_timer, and stop_timer. The UI acceptance test edits an original React table cell, submits it, edits a native form field, then saves and reopens the actual task.

## Shared dependency update and presentation ownership

`scripts/install_hanlin_sdk.py` still verifies and executes the original installer bytes pinned in HanlinSDK.lock.json. After success it invokes `cloud/sync-hanlin-sdk.py` against the genuine installed Git checkout; `--check` checks both consumers without writing. The portable factory/catalog are exact original Git objects with provenance hashes. Updating the single SDK pin does not require a separately maintained document codec or renderer.

The task and Saved editor NavigationStack roots own nested rich editor presentation. The content Section supplies the same bindings and action handling in summary/editor modes but does not own a sheet from a recyclable Form row. New-task identity is held in State for the editing session. Full original-document history remains local to the editor, and accepting the editor updates the parent draft before the canonical task save boundary.


## Draft acknowledgement and intentional replacement

Each displayed editor or interactive preview owns an original `HanlinRichDocumentController`. Done and the canonical task/Saved Save await `commitPendingChanges()` before reading the latest bound document or constructing the task draft. Opening the nested editor and converting to plain notes use the same boundary. A failed acknowledgement leaves the draft open and reports the failure; disappearance does not save, and Cancel remains an explicit discard.

GSD's model stores an opaque String. The outer preview therefore retains the exact normalized document value beside its encoded bytes during an original SDK onChange callback. It reuses that in-memory value only while the current stored bytes still match. A genuinely different external String is decoded normally. This preserves transient SDK emission provenance without adding anything to the persisted format or creating a second state model.

Undo/Redo first prepare a copy of the complete document history, then call the original controller's `replaceDocument`. The host assigns the proposed history only after replacement succeeds, without creating another undo entry. An explicit plain-note conversion replaces the renderer's current document before recording the existing empty-string clear intent.

Pending edits participate in dirty/discard and interactive-dismiss guards. After a successful acknowledgement, Done invokes the parent save closure only for a semantically changed document; merely opening and closing an unread legacy task does not manufacture a rich body or rewrite unchanged raw content.

The original SDK acknowledges the shared part scope before invoking an action callback. Host callbacks read the resulting bound snapshot, retain identity/part/action validation, and do not call the commit barrier from inside perform. The existing canonical TaskStore mutation paths remain the authority.
