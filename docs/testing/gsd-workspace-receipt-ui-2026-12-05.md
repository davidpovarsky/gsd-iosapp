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
clearing through the same due-date transaction. These new cases and the actual UI
acceptance have NOT run at this source checkpoint.

Required canonical Core: e62d96d plus 80ff518 (notification field, transaction-current Saved
guard, issuing account scope before FIFO admission). The Core owner's existing native
19 functions/40 cases and follow-up7 functions/13 cases are inherited evidence, not
new UI acceptance. Do not rerun accepted Core suites merely to duplicate those counts.

Required next gates: native adapter cases; probe-free App compile; actual plan/Undo,
window ownership and account-transition behavior; original unchanged Calendar strict
case and focused visual acceptance. No TestFlight or complete21/28 gate is claimed.
