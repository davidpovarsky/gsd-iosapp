# GSD urgency receipt intent — 2026-12-05

Successor to 83a1cc9b86f3011804eb8402620ea72288d7214b on
fix/gsd-next-core-a81ecac4. Core owner:
agent-ba82755d15094045b6ed9346a7f1cb52, conversation
conv-a81ecac4a0fd467489df337f56ebd9e5.

## Product change

UndoableTaskAction.urgent(Bool) changes only the transaction-current task's
urgent flag in the existing TaskStore receipt transaction. Importance comes
from that current row. A caller marking urgency no longer needs to derive a
whole quadrant from its rendered snapshot. Actual postcommit receipt creation,
outbox, validation, Saved admission and window/account scope remain the same
original mechanisms.

TaskMutationField already has an urgent field. The existing conditional
inverse therefore restores urgency while preserving importance and unrelated
fields changed by another original writer after the action. A changed urgent
flag refuses the inverse. A matching desired urgent value is a no-op with no
receipt, clock, new ID, queue entry, reminder or mutation callback.

The original quadrant intent still changes both quadrant fields when the user
actually chooses a quadrant. The UI owner should call .urgent(true) from the
existing TaskActions.markUrgent path and continue using its original
window-scoped committed receipt/Undo controller.

## Native qualification

Mac2, original GSDKit package and GRDB resolution, Swift 6.4, two jobs,
isolated original package build/cache. Only five new test functions were run:

| Cases | Boundary |
| --- | --- |
| 4 | Desired urgency true/false and initial importance true/false; a second original repository changes importance after rendering and again before Undo. Receipt and inverse preserve the actual current importance and rich-content bytes. |
| 4 | Matching desired urgency with both importance values leaves every original row, queue and effect unchanged. |
| 2 | A later urgency decision refuses the stale inverse without overwriting data. |
| 2 | Transaction-current Saved state refuses the urgency action before clocks/effects. |
| 1 | Original SQLite outbox trigger failure rolls the whole action back without a receipt or effects. |

**All 13 cases passed**, native test time 0.133 seconds. The run was terminal,
source-unchanged, child reaped and had no remaining process-group members.

The first attempt, urgent-receipt-red, did not compile or execute tests:
SwiftPM could not spawn swiftc -print-target-info (EAGAIN 35). That exact
infrastructure failure is retained and is not counted as a behavioral baseline.
After the neighboring owner's existing build became terminal, a bounded
native capability probe succeeded. The focused candidate then passed without
changing system limits, killing another owner's process, changing job budget
or relaxing test requirements. The neighboring UI owner was immediately
notified that the native slot was released.

Evidence directory:
/Users/m1/builds/gsd-next-core-a81ecac4-evidence

- urgent-receipt-red.log SHA-256:
  8f148d50cc8e3c78014076ab9af81de2f7bee37dc9a1e6c3c2cdbceb2f014343
- urgent-receipt-green.log SHA-256:
  d4ceea302454cbe69090422c6eb9c1a923719c3d0eb600a45ea2dd3628442b9f
- urgent-receipt-green-result.json SHA-256: b7f4f8ac9e03090e8c415be340b9a19a61b75cd3f93fcb0a4ebd92e9b0e02e81

The source-bound result retains every compiled input hash and exact native
command. Existing accepted Undo40, boundary13, dataset66+1, planned-date,
Wire and 24-hour evidence were not rerun. This source qualification does not
claim the UI caller has been integrated or accepted; that remains the UI
owner's handoff.
