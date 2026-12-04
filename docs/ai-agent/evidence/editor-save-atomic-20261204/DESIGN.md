# Atomic editor save proposal — 2026-12-04

Status: design and read-only source review, before product edits and before the new focused RED gate.

Base: 83a5768558d1883a43657bf350ea658c1c5c2c7c
Branch: fix/gsd-editor-save-atomic-20261204
Worktree: /mnt/development/projects/worktrees/gsd-editor-save-atomic-ffe07-20261204
Conversation: conv-ffe07ff435bd42b8822960d4fe2aed3c
Agent/run: agent-e1f176b10cc642a8a92c90a69a5cdda8 / chat-08791f8b64f94ed8846bca1688908f56

Fresh ownership: 10:40:03 UTC Heartbeat, Git worktree/ref and actual process inventory. The existing native owner remains active on e58 UI/device acceptance and Lorvex native gates. Root assigned this core lane; no competing TaskStore edit or own native job is present. QL-11-FLOW was refreshed at 10:34 and remains open.

## Shipped impact and current defect

Actual tracked callers:

- App/Editor/TaskEditorView.swift:672 — editor save and its existing missing-task message.
- App/Saved/SavedEditorView.swift:185 — saved content editing.
- App/Sweep/SweepView.swift:311 — review edits.
- Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDHanlinHost.swift:339,352.
- Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDTaskRichContentActions.swift:39.
- Packages/GSDHanlinAgent/Sources/GSDHanlinAgent/GSDTaskWorkspaceMutations.swift:29 — due-date changes.

TaskStore.saveEdits currently fetches a live row, merges the user's changes through the original EditorMerge, then awaits general save. General save performs a second read only to preserve savedAt, normalizes/validates the old merged row, and later queues/upserts it. A concurrent update between the first read and final write can be lost. A removal after the first read can be undone by the final upsert despite saveEdits' documented false-on-missing contract.

The existing three saveEdits tests exercise a change that completed before the call or an initially missing row; they do not close this in-flight race. Original rich persistence coverage also starts with an already persisted competing edit.

The unused updateSavedNotes API was inspected but deferred: tracked Swift callers are tests only. Archive/restore is deferred because its explicit-at path also serves backup/import authority.

## Exact intended source scope

Only TaskStore.saveEdits plus focused new tests/support and evidence. TaskRepository, SyncQueueRepository, EditorMerge, EditorDraft, TaskValidator, canonicalTags, general save(), models/schema, UI/host/renderer, wrappers, and retry policy remain byte-identical.

Preferred implementation: call the existing mutateTaskAndEnqueue repository seam directly from saveEdits under the existing Store queued-mutation FIFO. This intentionally avoids changing mutateCurrentTask's timestamp policy: that helper shares one timestamp, while the original saveEdits -> save path reads the clock independently for the task and queue. No general save refactor or new repository API is required.

The small save preparation sequence is kept exactly equivalent to general save by invoking its existing original functions. It remains local to the one changed entry point; test controls compare this behavior to the existing general save path where useful.

## Transaction and policy

After queued admission, check cancellation, capture the existing injected clock and the current default reminder value, and enter the original atomic repository method with includingTaskGraph:false and the existing syncQueue.

Inside each original repository transaction:

1. The repository fetches the current row by original.id. A missing row returns nil before merge, clock, queue or effects.
2. Call original EditorMerge.merge(current: current, original: original, edited: edited) unchanged. The original row identity is authoritative even if edited.id differs.
3. Retain current savedAt through the original merge. Refuse an existing Saved-and-completed result with savedItemRequiresReturn before any clock read, as general save does.
4. Canonicalize the merged tags with existing canonicalTags, retaining original first-occurrence order and lowercase/dedup rules.
5. Resolve only a nil notifyBefore from the captured default reminder value. Keep existing explicit values and the original grouped due-date/reminder merge.
6. Stamp updatedAt from the first injected clock reading, then run the unchanged full TaskValidator.
7. The queue factory resolves the original retained per-ID pending/failed/delete generation and creates the original .update payload with a second independent injected clock reading.
8. Existing GRDB code writes row and queue atomically and returns the normalized committed Task. Existing bound/unbound enqueue policy, Noop behavior, capability failures, payload validation and retry rules are unchanged.

Default reminder is sampled once on this command's queued admission and captured as an Int for the sendable transaction closure. The old asynchronous path read it after its second external fetch; no atomic settings/row cross-store contract existed. Every retry rereads the task and generation and performs the two clock reads again when reached, while this command keeps its admitted settings value. This timing decision must be explicit in review.

Release the FIFO after the repository returns. If nil, return false. Otherwise emit onMutation only when enqueue succeeded, refresh the reminder using the committed normalized task, and return true. Preserve callback-before-reminder relative order; move the callback after commit so a rolled-back edit cannot publish success. Do not check cancellation after commit in a way that suppresses required effects.

## Preserved original merge semantics

The original engine remains authoritative: only editor-owned fields changed relative to the opened baseline win; all other current fields survive. Plain description and rich content are one group, with the original explicit-clear policy. Due date, notificationEnabled and notifyBefore remain one group. Completed state, completedAt, timers, Saved placement, createdAt and other non-editor fields continue to come from the current row.

Existing Swift Equatable/canonical-Unicode comparisons are not redesigned. Exact current rich bytes must survive an unrelated title edit; an intentional rich edit follows the original engine. No new dependency cycle policy, field limit, normalization or renderer is introduced.

A save with no edited field still performs the existing timestamp, queue and reminder work. A missing row returns false. Unsupported repository/queue configurations retain the atomic seam's explicit fail-closed boundary and may refuse before a missing-row result; production App constructors use the same original GRDB writer pair.

The external Saved, Watch, intent, workspace and rich-action prechecks remain separate. This generic editor command does not become an atomic Saved-only or idempotent action API. A concurrent return from Saved must stay returned; this scope does not change a saved editor's outer UI precondition or active owner files.

## Original RED and focused candidate checks

Use real original GRDB repositories, actual queue tables, original immediate-error busy behavior, actual separate pools where requested, and product calls once. Reuse the reviewed scheduling adapter only by forwarding to the real original atomic seam; no mock persistence or client retries.

Primary RED scenarios:

- Hold the original first external read, persist a concurrent title/description/rich/checklist/completion/timer update, then let an editor change a disjoint field. The original later write must reproduce the lost current data.
- Hold the original read, perform a real delete/tombstone (and a real archive where the fixture can call the established repository without changing its policy), then release. The original must reproduce resurrection; the candidate must respect actual ordering and never recreate the removed live row.
- Two concurrent saves based on the same opened row edit disjoint fields across one Store, two Stores sharing a writer, and separate pools on one database. Both successful writes must retain both changes and create exactly one original outbox per acknowledged save.

Controls and failure boundaries:

- Initially missing row returns false with no clock/queue/callback/reminder.
- Current Saved state is preserved; existing Saved-and-completed refusal keeps priority and zero clock effects.
- Original title/description/rich/reminder-group behavior, canonical tags, default reminder, full validation and original two-clock task/queue stamps.
- Actual row abort and bound queue abort roll back all row/queue bytes and emit no callbacks/reminders; unbound statement failure and Noop remain explicit original policy.
- Retained generation and conflicting generation fail closed without state changes.
- Current row readback and once-only callback/reminder order; cancellation-before-admission remains no-write, no postcommit suppression.
- Reuse only the three original TaskStoreSaveEditsTests and the directly affected original rich-save test, plus narrowly necessary merge/domain controls if a concrete ambiguity requires them. Do not rerun full model/UI/endurance suites.

The old read barrier releases on a captured read or operation completion because the candidate removes that external read. Assertions follow actual operation order; no forced sleeps, broader deadline, retry client or weakened parallel scenario. Native dispatch requires another fresh Mac2 process/space check.

## Existing open limits

The earlier Saved first candidate remains 45/46 FAIL with SQLITE_BUSY; isolated and traced later passes do not close general contention. The unchanged bounded retry may explicitly exhaust. Cross-store asynchronous reminder ordering and the active owner's standalone wrapper integration remain open.

This lane does not change general save(), setFocus, rank, archive/restore, updateSavedNotes, rendering, editor UI, host adapters, production deployment or TestFlight acceptance.
