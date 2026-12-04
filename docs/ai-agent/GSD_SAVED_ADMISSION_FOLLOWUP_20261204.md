# Saved admission follow-up

## Scope

This follow-up qualifies the original competing Saved requests against the
per-file write admission implementation in commit
`d2429e565dcb0fcae552cbd07cc0a89cde21d33f`. Product code, SQLite retry policy,
timeouts, clocks and queue behavior remain unchanged.

Only `competingSavesAreOneWriteAndOneExistingNoop` runs, with the original three
writer modes: one store, two stores sharing a writer, and two stores using separate
pools for the same file. The original parallel calls and assertions require both
requests to succeed, both Undo snapshots to equal the persisted row, one queued
write, one mutation callback and one reminder cancellation. There is no client
retry.

## Exact fixture restoration

The test file is the original untraced `e544e6c2` source. Its assertions,
parameter cases, async calls and scheduling are unchanged. The trace observer
and its installation/reporting calls are removed.

The current support file also contains a later accepted
`mutateTaskAndInsertSuccessor` forwarding method. That adapter remains
byte-identical. Removing it only for the mechanical comparison yields the exact
original untraced support `da79e7aa`. This corrects the initial allocation's
whole-file restoration wording, which would have removed the accepted adapter.
The resulting support is `f6bc5fef`; the retained adapter is `688c8f05`.

## Preserved history

The original full Saved candidate gate passed 45 of 46 cases and returned
`SQLITE_BUSY` in the competing separate-pool save case. Its raw log
`62b4fdc9` remains preserved. A later unchanged isolated three-case run passed,
and a traced full run passed 46 cases; neither retrospectively changes the first
failure or establishes an unconditional contention guarantee.

The separate write-admission implementation subsequently passed its own
27-function, 52-case gate. That result remains an independent prerequisite; this
follow-up does not run those 52 cases again.

## Execution boundary

The qualified source manifest contains the same 380 inputs as the admission
gate, with only the two permitted fixture files changed. The existing closed
build workspace and its private caches are reused. Before staging, all 204
preserved admission product files and their metadata matched the original
custody manifest. Original admission sources, logs, receipts and preserved
Products remain separate from the incremental build.

The controller retains the original 600-second build budget, 180-second selected
test budget, one build worker, source verification and owned-session cleanup.
Its selection is fixed to one function and three cases; it cannot accept a
different selection through command-line arguments.

## Result

The single selected run passed on 2026-12-04 at 22:28:22 UTC: one function and
three parameter cases. Both calls succeeded in every mode; the original
assertions verified the persisted Undo snapshot, one queue row, one callback
and one reminder cancellation. The build and native process exited zero,
with no cleanup signals or remaining owned session members.

The actual result is `c8489105`, native log `65f357bb`, and source manifest
`aaffff44`. All 380 source inputs matched before and after both phases.
Independent post-run custody `a73ebf93` confirmed that the earlier admission
Products and evidence stayed unchanged, and separately preserved the Saved
run's 204 product files. The controller review `95f1ff2d` is source-only;
it is distinct from this actual native result.

This targeted pass closes the selected three-case follow-up on the admission
product. The earlier full 45/46 failure remains a historical failure, and the
full Saved contention gate has not been rerun.

## Limits

This is a focused native package regression check. It does not rerun or qualify
the entire 46-case Saved gate, real multi-window interaction, cross-process
writers, arbitrary contention, UI, sync accounts, physical devices or release
delivery. In particular, the old isolated three-case gate already passed before
admission changed, so a new isolated pass alone cannot establish the cause of
the earlier full-gate failure or general load reliability.
