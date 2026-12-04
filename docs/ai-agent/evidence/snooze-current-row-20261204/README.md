# Atomic current-row Snooze — 2026-12-04

## Scope and behavior

This isolated change is based on `6950deb8dda1570eeb7f17f10b38da5e7b8c8e95`.
Only the production body of `TaskStore.snooze(_:by:)` changes. The repository,
notification handler, Watch/UI callers, queue protocol, schema, general save and
focus/ranking actions are unchanged.

The original method fetched a snapshot, awaited outside its later queued write,
and used the caller's task when that read found no row. A concurrently added
child or Saved transition could therefore be overwritten, and a deleted task
could be recreated. Its old enqueue path could also notify mutation before a
subsequent task-row write failed.

Snooze now uses the existing `mutateCurrentTask` transaction. It reads the
current persisted task, changes only `snoozedUntil` and `updatedAt`, and preserves
the existing current-row/generation/outbox rules. A missing task returns without
clock, queue, callback or reminder effects. One clock value per transform attempt
sets both task fields and the queue timestamp. The successful normalized committed
task is passed to the existing reminder hook after commit.

The original `min(preset.interval, FieldLimits.maxSnoozeInterval)` remains exact:
no new lower bound, normalization or custom-interval policy is introduced.
Store-level Snooze still permits current Saved and completed tasks. Existing
notification eligibility checks remain unchanged. An identical timestamp/preset
still performs the original write and notification behavior.

The already reviewed repository is byte-identical at SHA256
`a8aec50374e6a7dfd904495a7d7b8aa6e318b039fb154a3cc56a005dcb4c1264`.
Its supported same-writer GRDB and explicit Noop behavior, bound queue rollback,
legacy unbound behavior, capability refusal and bounded BUSY/LOCKED retry are
unchanged. Unsupported custom queue wrappers fail clearly before a write.

## Original-product RED and candidate GREEN

Both runs use the original GSDKit Swift package, GRDB, outbox and injected store
clock on the reserved Mac 2 workspace. Neither run invokes a simulator or backend.
All 132 production source files plus selected tests/package files were compared
with GCP before dispatch: 142 total hashes, zero mismatches. The exact commands,
source hashes, exit statuses and raw-log hashes are in the phase receipts.

| Phase | Exact scope | Result | Raw log SHA256 |
| --- | --- | --- | --- |
| Original product, job849f90f8687f | 7 functions /14 cases | 13 fail, 1 pass, 24 issues; exit1 | `375b9f2d46897daba524634866a87b3012faefbb46ffd98daf7114129182acf4` |
| Candidate, job719c63d16702 | 15 functions /23 cases | All pass; exit0 | `531f97ac9d3740151859b13ff9a33c1b8bf303aa7a9c70443f9d60865e5eebb7` |

The RED was compiled and executed against unchanged Store SHA256
`048ace15069e720e6edd0b34368a38ea080dfa12e30427dd622cd7589bdd2710`.
GREEN uses Store SHA256
`105db40dbf9a305e79319f66d3056f1512f25d7aff4b5312d25d7633d704bdd3`.
The new tests and affected fixture changes are identical across these phases.
There was no fixture compilation failure or intermediate Snooze rerun.

The new cases cover:

- Deterministically gated stale-read histories with one Store, two Stores sharing
  one writer, and two Stores using separate pools on one actual database. Child
  additions and Saved transitions survive; original Store deletion leaves exactly
  its generation-bound delete tombstone and never gets resurrected.
- A missing target with no clock, queue, callback or reminder effect.
- An advancing clock and stale caller with current completed/title/notes/rich
  state: one timestamp, preserved current data and one queue item/callback.
- Actual SQL abort triggers for the generation-bound queue insert and task update:
  the row and retained generation binding remain unchanged, with zero postcommit
  callbacks or reminders.
- Typed unsupported-queue refusal before any persistent or postcommit effect.

The scheduling gate pauses only the old external snapshot read. The candidate
has no such read; its operation finishes before the queued competing action.
This proves removal of the reproducible split-read gap, and is not a new
contention/load benchmark. The existing repository concurrency/retry receipts
remain their own scoped evidence.

The additional original tests verify the one-hour preset, one-year maximum,
reminder rescheduling, Saved cancellation, original notification completed/Saved
refusals, and background resume → committed write → suspend ordering.

## Minimal original-fixture substitutions

Three existing Snooze call sites used a missing row or a queue that could not
participate in the approved atomic contract. Their original behavioral
assertions are preserved:

1. Reminder-hook Snooze now seeds the actual task in the original repository.
2. The notification Snooze happy path now uses the original same-writer GRDB
   queue, retaining the exact expected single update and timestamp assertions.
3. Only the Snooze argument of the background-window case uses that real queue;
   the original postcommit callback records the committed write. Complete,
   foreground and unrelated failure fixtures retain their prior queue behavior.

The explicit unsupported-wrapper case records the deliberate fail-closed
boundary. No shipped constructor changed.

## Ownership and limits

Conversation `conv-ffe07ff435bd42b8822960d4fe2aed3c`; worker
`agent-e1f176b10cc642a8a92c90a69a5cdda8`; isolated branch
`fix/gsd-snooze-current-row-20261204`. Fresh ownership, Asana, Git and process
checks preceded assignment; zero native processes were observed immediately
before both actual test dispatches. An intervening unrelated Cherri diagnostic
was allowed to finish without interference before GREEN was launched.

This receipt does not close the earlier Saved full-gate 45/46 failure.
Its explicit SQLITE_BUSY outcome, separate isolated diagnostic and test-traced
follow-up remain preserved in the Saved evidence. Bounded contention may still
surface a clear error; trace instrumentation can perturb scheduling and cannot
explain the earlier untraced failure. No retry or timeout is increased here.

Cross-Store asynchronous reminder ordering remains an explicit limitation.
Outer notification/Watch eligibility checks still have their existing return
contracts; this Store change does not claim a new atomic handler outcome.
General save/saveEdits, completion/deletion redesign, focus/rank, native UI,
iPhone/iPad acceptance and TestFlight remain outside this commit.
