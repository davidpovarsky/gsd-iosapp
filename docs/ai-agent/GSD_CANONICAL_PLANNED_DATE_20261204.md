# Canonical planned date: core and local persistence

This phase adds a distinct planning/start instant to the original GSD task model and its three local lifecycle records. It does not enable the visualization action yet. The Store command, unread-write protection, wire/sync/PocketBase compatibility and UI integration remain separate required phases.

## Presence contract

`Task.plannedDate: Date?` is independent of the due date, timer start, snooze, Saved placement, focus date and reminders. Setting it to nil is an explicit clear. `hasReadPlannedDate` distinguishes that clear from a legacy task that never carried the field:

| Input/state | Public value | Read flag | Encoded task JSON |
| --- | --- | --- | --- |
| Missing field / default initializer | nil | false | Key omitted |
| Explicit clear via setter or JSON null | nil | true | `"plannedDate": null` |
| Date supplied or assigned | date | true | `"plannedDate"` with the caller's existing Date strategy |

The existing outer Task decoder explicitly checks key presence, then null, then decodes Date. An optional nested decoder alone cannot preserve explicit null. The private backing uses the original configured encoder strategy, including the existing fractional ISO export and millisecond encoding. No previous task key, export envelope/version or rich-content bytes are rewritten. Synthesized equality intentionally distinguishes unread nil from known clear.

The initializer's trailing optional date defaults to unread; use the property setter to express an explicit clear:

```swift
var task = Task(id: "task", title: "Plan", urgent: false, important: true,
                createdAt: now, updatedAt: now)
task.plannedDate = chosenDate  // known value
task.plannedDate = nil         // known clear; hasReadPlannedDate is true
```

## Original components and behavior

The additive `v12-planned-task-date` migration adds nullable `plannedDate` and non-null `plannedDateKnown` defaulting to false to `tasks`, `archivedTasks` and `deletedTasks`. Existing rows become unread. No indexes, queue JSON, cloud-library payloads, generations or old row columns are rewritten. All three original record mappings carry the value and flag; a stored non-null date is known even if an imported/raw row retained the default flag.

EditorMerge applies a represented planning edit only when its presence or value changed from the editor's opening snapshot. Unread legacy edits and unchanged known snapshots preserve the current persisted planning value. The existing due/reminder group, rich-content rules and other merge behavior stay intact.

RecurrenceEngine reuses its original calendar advance function for a known planning value, preserves known clear or unread state, and retains existing lineage, subtask-ID, rich-content and time-tracking rules. It introduces no second recurrence engine.

TaskValidator checks the new date after all existing validations. The date must be finite and representable by the original four-digit fractional ISO formatter, allowing its existing millisecond normalization. No due/planning order, future-only rule or planning horizon is introduced. The new typed error is `ValidationError.plannedDateInvalid`; the UI/localization owner must review its message key, “Planned date is not a valid timestamp.”

## Focused evidence

The immutable evidence root is `/mnt/development/projects/evidence/gsd-planned-date-core-ffe07f-20261204`. Original source base: `904bd53a8966f7acae6c42d3fa7d25e7d7d75e00`.

| Gate | Observed result |
| --- | --- |
| Original-interface presence, import/export and actual GRDB lifecycle round trips | 3 functions / 18 cases: 12 missing-capability failures, 6 missing-key controls passed; 16 assertion failures. Original product unchanged. |
| Two existing migration schema oracles, original source, separate skip-build invocation | Both failed because their old expectations omitted already-shipped v11 richContent. Archive expected 28 columns, actual 29; live expected set omitted richContent. |
| Candidate attempt 1 | Compilation stopped before tests on an Apple Swift 6.4 nested-private-type metadata verifier failure. The backing type became internal; the backing property and public API stayed unchanged. |
| Candidate attempt 2 | Product compilation passed; seven missing inner `try` tokens in new Swift Testing fixture expressions stopped test compilation. Zero tests ran. Only those seven tokens changed, with exact inverse and unchanged original fixture prefixes. |
| First executed candidate gate | 22 functions / 63 cases: **62 passed, 1 failed**. All 57 planning cases, both corrected schema controls and three other original controls passed. The unchanged `everyEditorFieldTheUserChangedIsWritten` oracle failed. This complete gate remains recorded as FAIL. |
| Exact unchanged editor control on preserved original Products | One case failed before any planning change was present. The original compiled Task values differed only in `richContent`: original merge produces an explicit empty string when plain description changes, while the old expected Task retained nil. No build or other test was run. |
| Targeted corrected editor oracle | That one method passed once. Only its expected Task copy sets `richContent = ""`; the edited input, merge call, all other fields and all other test methods are unchanged. The nine product files are identical to the first executed candidate. |

The 12 original failures are paths through one absent-field capability, not 12 unrelated bugs. The old schema-oracle corrections add only existing richContent and the two new columns/count; every other migration/index/data assertion is retained. Original presence fixtures are preserved byte-for-byte before candidate-only additions. The final acceptance packet is **62 prior passing cases plus one targeted passing case**, not a single 63-case GREEN run. The complete 62/63 failure, the original one-case failure and both zero-test compiler attempts remain immutable.

Original raw-log SHA256: `77b652430efc51a32ec7f153e90089e3c4bcb4056e3df129a3e863c6e2b36c12`.
Original schema-oracle raw-log SHA256: `f8c4245a1480e3c44ce939d174afa73d2bb99473409fb145cbf75713d219ebdf`.
Classification receipt: `2edc15c4839ef9dcac3db16ebc89a393b25034b592ba018eb6ac8132a6d01484`.
Closed original Products were preserved with full metadata/content and independent inodes before candidate source staging; receipt `04e9f20fd97894ca4f0259f6905aa5ce4ae61fa406e42a107af8bb354702f849`. The first executed candidate Products were also independently preserved before the one-oracle correction, receipt `b9e23b7c57dd319b1df02040834f39ba02a955f4ef061c3581f1f0a2eb0a1020`.

| Final evidence | SHA256 |
| --- | --- |
| First executed candidate result, 62/63 FAIL | `78e7bed08abc26593f53a72dde78dcd0fe7898a85d6b4d82bfbe5870e1a8afa2` |
| First executed candidate raw log | `ef9eaf845e1028b8cc2565aae0ce61a528815e063752fde765313727bb6a5cf7` |
| Original compiled editor control result | `7e6442eb1abd7f7fd570944129fad0cfb0fdec992320caed0e1043b720b8eb20` |
| Original compiled editor control raw log | `4311c277c91eea94b43960df23a514d38895f7e41c35aa38e9d995133caf54cb` |
| Targeted corrected editor method result | `a60320810f9cc45b2d9bb8d4f4757d9049654ee4177ac5037114d3b1c489e8c2` |
| Targeted corrected editor method raw log | `29472dcd23d8ff7d663b61944460781dc7f17bfbe4452114c7e9c5df89b09438` |

The original compiled control used the official toolchain test helper with an exact method filter and a hash-bound original test bundle. Its initial relocated-loader setup failure ran zero tests and is retained separately; correcting runtime environment delivery did not alter the original bundle. Both candidate runs rechecked all 380 package inputs before and after execution and closed their owned process sessions without cleanup signals.

The final scope is fourteen files: nine original product files, two new fixture files, two narrowly corrected original fixture files and this handoff document. The independent source review `fa617be83f746f1789e390d642fb938252e40d2bf61d74378f5b892a6f5946ba` binds the nine product files and the presence/metadata corrections. The one editor-oracle addendum is separately recorded as `9187bff8b9dc17b5b6239a669a07ec51c7e42b2996744e80b623fe0650534241`.

## Delivery boundaries

This core phase proves representability and local lifecycle persistence only. An unread full-task upsert can still overwrite a known local field until the separate original repository write-preservation phase is implemented. Cloud queue drain, remote omitted/clear handling, library backfill and old-client creation/restoration need their own source changes and real acceptance evidence. Omission-safe updates on an existing server row do not prove old-client new-row restoration compatibility.

TaskStore, TaskRepository, archive/trash repository commands, wire/sync, PocketBase/gateway, UI/SDK/VIZ and release files are outside this change. The concurrent admission repair is a separate root-owned change. Keep `allowsPlannedDate` false until the canonical command, persistence and transport contract are accepted; retain all existing original engines and components.
