# GSD daily focus: atomic mutation on the current row

Date: 2026-12-05 UTC  
Conversation: `conv-a81ecac4a0fd467489df337f56ebd9e5`  
Core owner: `agent-ba82755d15094045b6ed9346a7f1cb52`  
Asana: `1221195730135425`  
Parent source: `b697adbc7c7ff74c9fc48f0add08b51118a3fd6e`

## Product problem and change

The original `TaskStore.setFocus(id:date:rank:)` fetched a live task, changed its focus date/rank, then called `save`. Another writer could edit, archive, trash or delete the task between those operations. The stale save could overwrite that edit or recreate the removed live row. Its queue-first path also announced a mutation before the task write, and a failed write followed by failed queue cleanup could leave an orphan sync intent.

The existing method now executes through the original `TaskRepository.mutateTaskAndEnqueue` transaction under the Store FIFO. It reads the current row and pending generation inside the same original SQLite writer transaction, changes its focus fields, validates the resulting original model and commits its task/outbox changes together. A missing target remains missing. Callback and reminder effects consume the committed row after the transaction succeeds.

This changes one product method in `GSDKit/Sources/GSDStore/TaskStore.swift`. It adds no database, table, task identity, alternate Store, UI adapter or new public API. Existing App and watch callers keep the same signature.

## Preserved original contracts

- The focus day string and rank retain their original representation, validation and ordering. Clearing still writes nil for the supplied cleared fields. A matching request retains the original save/stamp behavior.
- Current unrelated content, rich-content UTF-8, planning presence/value, dependencies, subtasks, timer data, completion, urgency/importance and reminders survive a competing writer.
- The current Saved/completed guard applies inside the transaction. A removed target performs no clock read, enqueue, reminder work or callback.
- Original tag normalization, legacy nil-reminder default and independent task/queue clock readings remain.
- Queue generation resolution uses the original per-task pending/failed binding rules.
- The existing repository policy is explicit: a bound enqueue failure rolls the mutation back; an unbound enqueue failure retains the original local best-effort mutation and omits the push callback. This patch does not change that policy.
- Failure of the task row write rolls back any newly inserted queue row, even when a separate queue-delete cleanup would fail.
- Cancellation arriving from the postcommit mutation callback does not misreport or roll back the already committed operation. Reminder effects still receive its committed row.

## Native qualification

Mac2: `b9c3396a-d75c-4700-870e-9cb7387c97ae`, original Apple Swift/Xcode toolchain.  
Private worktree: `/Users/m1/builds/gsd-next-core-a81ecac4`.  
Evidence root: `/Users/m1/builds/gsd-next-core-a81ecac4-evidence`.

The original source first ran `TaskStoreFocusAtomicTests`: 8 functions / 20 cases, with 49 failing assertions. These original files and source manifests are retained:

| Evidence | SHA-256 |
| --- | --- |
| `focus-atomic-red-result.json` | `5d5ae2dbf53fb16df5851cc138cf84f016622f62344cc5337c985fa241214bb8` |
| `focus-atomic-red.log` | `e7d227931f8416c159b4b72b16c97d34ebd678e2f2dd15484205ce698c009aa0` |
| Original test fixture | `eed1797d858fd8eb54d1c9bf724e3b541f6ad490af2ef459f2e1ef3eb8ee9533` |

One of those 49 assertions was an invalid reminder control fixture: 90 is not an original allowed default, so the existing settings decoder normalizes it to 15. Only that control changed to supported 120, with an added assertion that the setting is 120 before the operation. `focus-default-control-correction.json` records this correction; the original failure remains. No product rule or acceptance requirement was weakened.

The candidate then ran `TaskStoreFocusAtomicTests|TaskStoreSetFocusTests` with one Swift job. **12 functions / 24 cases passed**: 20 new cases and all 4 directly affected original cases. The existing tests were unchanged. The new cases cover:

| Case group | Cases |
| --- | ---: |
| Current peer edits survive setting/clearing focus across planned-date presence | 6 |
| Concurrent archive/trash/delete never recreates a live target | 6 |
| Transaction-current Saved/completed refusal | 1 |
| Mutation callback observes the committed row | 1 |
| Original bound/unbound queue failure behavior | 2 |
| Task write plus cleanup failure preserves exact original task/outbox rows | 2 |
| Cancellation after commit preserves truthful result and effects | 1 |
| Original tag normalization and supported default reminder | 1 |

Candidate terminal: 2026-12-05T23:06:04.156224Z. Compilation 27.15 seconds; test execution 0.247 seconds. The source manifests match before/after, the native child was reaped and its process group is empty.

| Candidate evidence | SHA-256 |
| --- | --- |
| `focus-atomic-green-result.json` | `fa978d7853e283e6129816e2b70f0473bfdce292bf821c8c9ceb529a93716f43` |
| `focus-atomic-green.log` | `2272290b4ac5864d48dd6c00c2b9aef66c272a3de4be53eb81f4b015d6effb61` |
| Tested `TaskStore.swift` | `cb6d99c6b070126f4ed32f6d5a47ca3858fd9a5a4b616a60670372668d37df00` |
| Tested new focus test file | `9fffb373377139057b2b2d080d2797be7eca48f4f8071741c56559d9b76b859a` |

No accepted 149-case, Wire50, 24-hour, Undo or dataset suite was repeated. These are native Store/SQLite/outbox results; UI interaction and release acceptance remain with their current owners.
