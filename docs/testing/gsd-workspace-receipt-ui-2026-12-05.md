# GSD original workspace planning and committed Undo

Conversation: conv-a81ecac4a0fd467489df337f56ebd9e5
Owner: visual_ui / agent-811a871d3ea84bc0b1f3c4dc141c0efa
Source workspace: /Users/m1/builds/gsd-ui-next-a81ecac4 (Mac1)

## Product changes

The original GSDTaskWorkspaceMutations now returns the original TaskStore receipt after
its complete transaction for completion, quadrant, due/planned date and dependencies.
No-op returns no offer. The renderer never constructs a receipt or writes an inverse.

The existing UndoTaskController remains owned by ContentView, one instance per window.
The original Matrix, Browse, Sweep and Saved actions receive that instance. Successful
task actions offer recovery directly to their window instead of broadcasting global
notifications. Mark urgent, ordinary moves and completion use the conditional inverse,
preserving unrelated concurrent edits. Saved and Trash keep their original Store recovery
paths. Account admission changes clear offers and invalidate the Store's receipt scope;
late async offers carry the issuing controller admission ID. Each timer belongs to an
offer UUID, including repeated actions on one task.

The workspace projects canonical plannedDate and enables the original planned-date
controls. The original observation retry consumer ec69be9521b5915cc775b3904f3341246c51cced
and its three EN/HE strings were recovered verbatim, preserving the last loaded snapshot.
Seven new Undo messages have English and Hebrew entries; all prior catalog entries are
preserved.

## Validation status

Source and catalog integrity checks passed. Two new real-GRDB adapter integration cases
cover planned-date receipt/conditional inverse with an unrelated edit and notification
clearing through the same due-date transaction. Root ran both original-GRDB cases on
86173cf52a9dcd317d06ab79ee429593e2458dfe with original SDKf94: 2/2 PASS in0.104s,
finished2026-12-05 22:14:18 UTC,426 input files unchanged. Raw log SHA256:
59ebb08d50684d57ca880c5c819176a0a1fe64744a6db40a9146ff66e5b1fd11.
This qualifies adapter semantics only; actual App behavior remains a separate gate.

Required canonical Core: e62d96d plus 80ff518 (notification field, transaction-current Saved
guard, issuing account scope before FIFO admission). The Core owner's existing native
19 functions/40 cases and follow-up7 functions/13 cases are inherited evidence, not
new UI acceptance. Do not rerun accepted Core suites merely to duplicate those counts.

Required next gates: probe-free App compile; actual plan/Undo,
window ownership and account-transition behavior; original unchanged Calendar strict
case and focused visual acceptance. No TestFlight or complete21/28 gate is claimed.

## Transaction-current urgent intent

The ordinary mark-urgent action now consumes qualified original Core
b06fdbde79510fc567bad090161bc3f5b9057117 through `.urgent(true)`. The displayed
Escalation target continues to label the existing UI, but its possibly stale quadrant
never overwrites current importance. Existing per-window receipt admission, expiry and
conditional inverse are unchanged. Core13/13 focused native cases passed, including
concurrent importance before action and before Undo, no-op, Saved, stale refusal and
outbox rollback. These are inherited Core evidence, not proof of a native UI tap.

Original candidate52 integration9ee033c is included via root0d0a1a0. This source-only
checkout does not mutate root's running build or the separately frozen Mac2 Calendar
75d59a2/Kit0aa native test. No release or full21/28 acceptance is claimed.

## Late recovery feedback

The existing controller captures both its account admission and offer UUID before an
async restore. After the original Store finishes, stale refusal/error feedback is shown
only if both are still current. Opening a newer offer or changing account already clears
old feedback; a late result can no longer repopulate that alert or announce it through
VoiceOver. Original conditional inverse and Trash/Saved recovery calls are unchanged.
This is an App source change; native account/window interaction acceptance remains open.
