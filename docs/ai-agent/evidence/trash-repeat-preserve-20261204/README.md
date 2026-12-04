# Preserve the recovery copy on repeated delete — 2026-12-04

## Defect and scope

This change is isolated from commit
`7192e2a27a1d89421c7681267de2e11d54582f13`.
Only the queued `GRDBTrashRepository.trash(_:at:queueing:)` method and its
contract comment change. TaskStore, TaskRepository, SyncQueueRepository,
public signatures, backup overloads and the retention policy are unchanged.

The original transaction correctly preferred a current live task over a stale
caller snapshot. After that first delete, however, a repeated delete found no
live row and used the stale caller. It overwrote the only recovery copy and its
original deletion time. Restoring then returned the older title, notes, child
list, rich state, timer history and Saved state. Repeating delete near the
retention boundary also restarted the retention period.

The transaction now has three explicit cases:

| Current state | Recovery behavior |
| --- | --- |
| Live task exists | Save the current live task to Trash with the new deletion time. |
| No live task; recovery row exists | Leave that complete row, including original deletedAt, untouched. |
| Neither exists | Keep the original caller-snapshot fallback and new deletion time. |

The existence decision occurs inside the same original writer transaction.
No separate read or await is introduced. Existing recovery rows are not
decoded into a Task and re-encoded; they are not saved again. Read or decode
errors still throw, preserving the original transaction rollback boundary.

The subsequent live-row delete, queue-item save and queued-create/update
clearing remain byte-identical. Each acknowledged repeated delete still records
its original tombstone, generation and timestamp and invokes the original
postcommit callback/reminder behavior. This patch makes no queue-deduplication
or idempotent-callback claim. Restore still clears those deletes and enqueues
one original create carrying the recovered task.

The two nonqueued Trash overloads used by backup/import remain unchanged.
A newly live task still wins if both tables happen to contain the same ID;
that is a new logical deletion with its original new timestamp. The existing
retention duration and cutoff calculation are not changed.

## Original-package evidence

The original Swift package and original GRDB/outbox ran on the reserved Mac 2
workspace after fresh process/space checks. No native processes were observed
at either test dispatch. The transfer proofs compare all 132 production
source files plus the affected tests and Package files: 138 hashes, no mismatch.

| Phase | Scope | Result | Raw log SHA256 |
| --- | --- | --- | --- |
| Original queued Trash, job66a786761fac | 5 functions /8 cases | 4 failed, 4 passed, 24 issues; exit1 | `a398db183bc3a8573f49084d973befe57ffd906be6962063a37c6d6f5f9b0ea2` |
| Candidate, jobfee98f7f8b02 | 10 functions /14 cases | All passed; exit0 | `a7f4277fddf66abb34094c1fac2b4b0ee32302c11c9bc85ef2aa17c0ed12120b` |

Original Trash source SHA256:
`746e378283af2b334ec99c31d4f4b27400f3f438e2f9c289326c5ef3646ed2c1`.

Candidate Trash source SHA256:
`ed0748e4ec83fc99b1fc4b28ebc51919ee3d523bc3a80e1e84c51925f08ef597`.

The new test file remains exactly
`1e423b11730c0e61f85b010eba47ed493197f28c3a446a079a52a60a559d23f2`
between RED and GREEN. All original tests are unchanged. There was no fixture
compilation failure, client retry, enlarged timeout, test serialization change
or intermediate native rerun.

The new tests use real TaskStore delete and restore calls with actual GRDB
repositories and the original sync queue:

- One Store, two Stores sharing one writer, and two Stores with separate pools
  each perform a stale first/second delete followed by restore. The recovery
  row is compared column-for-column using the raw SQLite row representation,
  its domain snapshot and exact rich-content UTF-8 bytes.
- Existing generation-bound writes are replaced by the original delete
  tombstones. Two acknowledged deletes keep two tombstones and two callbacks,
  with original invocation timestamps. Restore removes both and enqueues
  one create with the latest recovered content and generation.
- A day29 repeat does not renew the original deletion time; the original
  retention sweep on day31 removes that same row.
- A live row still wins over older Trash data. With both rows absent, the
  original caller fallback, queue and notification behavior remain.
- Real SQL abort triggers refuse a queue insert or the clearing of a queued
  update after the task is already in Trash. Recovery bytes and all queued
  records remain unchanged, with no callback or reminder after failure.

These repeated-delete histories are intentionally ordered to model two UI
callers holding an old snapshot. They are not a new simultaneous-writer stress
or throughput gate.

The five additional original test functions cover first-delete clock identity,
other tasks' queue preservation, both queue failure operations, postcommit
reminder ordering, and an edit landing immediately before the Trash write.
Their expected behavior and assertions were not changed.

## Source and ownership boundaries

TaskStore remains SHA256
`105db40dbf9a305e79319f66d3056f1512f25d7aff4b5312d25d7633d704bdd3`;
TaskRepository remains
`a8aec50374e6a7dfd904495a7d7b8aa6e318b039fb154a3cc56a005dcb4c1264`;
SyncQueueRepository remains
`ca599a124b62c2a674290c3dba4b775bc1c9c174a663e1e02def0d805e0cdd2c`.

Conversation `conv-ffe07ff435bd42b8822960d4fe2aed3c`; worker
`agent-e1f176b10cc642a8a92c90a69a5cdda8`; branch
`fix/gsd-trash-repeat-preserve-20261204`. Live ownership, Asana, Git and server
activity were checked before allocation and refreshed at09:31:28 UTC. The
original native/UI/release owner remains active and was not modified or
interrupted.

The earlier Saved45/46 SQLITE_BUSY failure and separate traced follow-up
remain preserved with their original limits. No global or dependency retry,
busy policy, timeout or assertion changes occur here. Completion with a
recurrence successor requires a separate multi-record design and remains
outside this commit. General save/saveEdits, focus/rank, asynchronous
cross-Store reminder ordering, physical-device/UI acceptance and TestFlight
remain outside this scoped correctness proof.
