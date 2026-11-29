# Rich content backfill and body intent

## Goal and authorization

Complete the owner's approved rich task/reminder rollout without losing content that an older GSD build never read. This is a non-trivial persistence and sync correction within that approved work. The original Hanlin document format, renderer, SDK pin, and canonical task mutation paths remain the content authority.

## Persisted contract

| Stored value | Meaning | Outgoing task field |
| --- | --- | --- |
| nil | This row has not read or authored rich content | Omit rich_content |
| Empty string | The user explicitly chose plain notes | Send rich_content as an empty string |
| Nonempty string | An opaque original document | Send the exact string |

The existing nullable SQLite column and Codable task field already represent all three states. No new database schema is needed. Backups, queue payloads, archive and trash must retain the distinction. Unrelated edits retain nil; an intentional body edit or clear records the explicit empty string.

Pull contract 5 performs one full pull after contract 4, including rows behind the stored server cursor. The contract is completed only after active-task and library repair has succeeded. A legacy backup imported later is still protected by the row's unread nil state.

## Merge and concurrency policy

A rich document and its readable task note describe one content version. An unread local row may take a remote opaque document when their readable notes match. An explicit local empty value or authored document survives a local-winning or equal-version backfill. An absent remote field preserves the local value.

A newer unread local note that differs from a remote rich note is ambiguous. Keep the local row, the cloud document and the queued write. Report a typed sync conflict rather than publishing either body over the other. The task and Saved editors expose Use plain notes even for an unread row, with an explanation that saving replaces cloud rich content on the next sync. Choosing that action records an explicit empty value.

Active repair uses a single SQLite transaction: compare the complete current row and exact document bytes with the read version, then replace it without changing its timestamp or queue. A concurrent edit/removal wins. Re-read bounded races; unresolved movement retries without completing migration.

Archive/trash repair updates only the content column and its captured pending library payload in one transaction. Preserve owner, placement, timestamps, metadata version and pending status. A concurrent row or metadata change refuses repair.

## Placement transitions

Before publishing an unread archive/trash payload, check the corresponding authenticated active remote task as well as remote library data. Publishing a library item can remove the active cloud task, so body preservation must precede that operation.

Before publishing a restore's library tombstone or active task, repair its unread live body from the remote library copy. A newly archived row discovered after library capture is checked again before guarded deletion. These paths use the same body conflict rule and atomic repository operations.

For a pending unread task behind the incremental cursor, read the exact listed full record before publishing its fallback. Reuse a full record from the current pull only when record ID, task ID, owner and exact raw client version all match the new index. A changed version defers the write without spending a retry. The cache belongs to one admitted sync/drain.

## Verification

Meaningful test-first proof uses the actual GSDKit model, wire codec, cursor, queue and GRDB repositories against a deterministic PocketBase account. The original opaque fixture intentionally carries an unsupported future document version.

The retained test-first history is:

| Phase | Result | What it established |
| --- | --- | --- |
| Initial red on e636748 production | 9 methods, 7 failed, 23 issues, no skips | Advanced-cursor omission, queued overwrite, implicit clearing and library loss |
| First candidate | 79 of 80 passed | The remaining old Saved/top-three mock needed the real single-record GET route; its assertions were retained |
| Movement red | 14 methods, 5 failed, 28 issues, no skips | Active-to-library and restore paths could still discard an unread document |
| Movement green | 101 of 101 passed, no skips | Library publication and restore repair preserve the original content before destructive operations |
| R15 red | 1 failed, 5 issues, no skips | An unread buried task with an absent remote version must still use the established empty expected-version contract |
| Expanded candidate | 195 of 203 passed, no skips | Eight existing guarded-write cases exposed another mock returning a list envelope for a single-record GET |
| Final core green | 203 of 203 passed, no skips | Rich content, Saved/top-three, queues, guarded writes, session fences, account deletion, reminders, persistence and repository races |

The eight expanded-candidate failures were bumpedUpdateThenArchiveDelete, editBetweenPatchAndDelete, lostResponseThenArchive, newerLocalEditSurvives, restampAtAnyMillisecond, archiveAfterBumpedPush, sessionEndsDuringThePatch and bumpedWriteRestampsTheRow. Their live unread rows correctly triggered the new authenticated detail read. GuardedServer returned a paginated list instead of a task, so decoding failed before the expected PATCH, restamp, session callback or DELETE. Adding the actual PocketBase detail route fixed all eight. Nil fixtures and every original guarded-write assertion remain unchanged.

Final core proof ran for 87.23 seconds using the original jobs-2 runner. All 345 GSDKit source/package/test files match the canonical backfill candidate plus the separately approved auth commits, byte for byte. The source manifest is cc1f0a4e203aa3359b9496979fd704a5056425bf5c47794496dd63fd0b8b92ae; final receipt SHA256 is 22e12eb236ad5e1931b4128c4e7f183848a205177702871c8354ed15ecd97669. The approved auth correction retains its separate 46-of-46 passing proof. After ordered integration, all 345 files were rehashed and still match the exact tested manifest; neither auth nor core source changed during integration.

Acceptance includes advanced old cursors, stale pending rows, explicit clears, opaque-byte preservation, conflicting notes with an explicit resolution, conditional-write races, library pending-payload repair, active-to-library movement, restore movement, later legacy imports and absent remote versions. Test logs, red and green receipts, XML, runner and final source manifest are retained at /mnt/development/projects/evidence/gsd-lorvex-rich-content-20261129/gsd-backfill-core and on the Mac at /Users/m1/builds/gsd-rich-content-20261129/backfill-core. The evidence manifest SHA256 is 22dc277997f0077e64e3f051261e9dabead4214098ca542093616f60ca41aa87.

Final app binaries, rich UI/device gates, cloud cold-launch acceptance and release gates remain separate. Earlier f527/e636 app evidence remains historical. The original SDK owner is repairing a separately demonstrated input-state echo race; final iOS and Catalyst builds wait for that reviewed original SDK pin. Production cloud activation is also a required release gate.

## Review questions

1. Can an old task payload with no rich field erase a cloud document? It must omit the field and obtain the matching remote body before publishing its fallback.
2. Can contract-5 backfill resurrect a deliberately cleared document? An explicit empty value is known intent and must survive.
3. Can backfill replace a newer local edit during an await? The conditional repository transaction must refuse a changed row.
4. Can publishing archive/trash discard an active remote document? Body repair must complete before that destructive library operation.
5. Can restoring a conflicting unread row bypass the explicit body choice? Its cloud library copy and local queue must remain until the choice is made.

## Integrated checkpoint

Backfill commit 19aaa91f79999c106a6bb0f8e981735da537b35c is followed by the approved auth test and fix (59ce036a / 539fba96, exact content of 566f82ae / 4b7dfb3b), then the cloud empty-preservation and DELETE-framing fixes (6afabc4c / 81039c2c, exact content of 7c319619 / 4d12d51a). At code checkpoint 81039c2c97eb6de66d9ded3d1c0029be7f80045f, every tested core file matches the green manifest, both auth files match the approved source, and the entire cloud directory matches the root's final cloud commit. The following documentation checkpoint changes no executable source.

The independent cloud proof is 37 of 37 Node tests plus 9 real isolated PocketBase HTTP groups. Its receipt is /mnt/development/projects/evidence/gsd-lorvex-rich-content-20261129/gsd-rich-clear-4d12d51a-http.json (SHA256 a82479e0ce5da5d24bca68379e6156a6bfc935f8ea851072c0be37d0cdc65180). This is candidate-cloud evidence, not production activation.

## Original SDK input correction

The final original SDK revision is f8bb9565b45a5b26327b0c02b9c88d393caf20ee. It fixes the independently reproduced native input/state echo race in the shared original renderer. GSD consumes that immutable revision through its existing canonical installer; no host renderer or input workaround was added. The installer and its check both passed on Oracle. The shared portable codec and catalog bytes are unchanged; SOURCE.json now records the new revision automatically.

All selected OpenUI resources, including THIRD_PARTY_NOTICES.md and bridge.js.LEGAL.txt, match the original revision byte for byte. bridge.js SHA256 is f57229b984eefb69d4262acab4c12a2792fc25de0d16a47f975e52b27eaedb2b; the new lock SHA256 is 8d2f6f609f1b9a6d1c70cf0b9a0cea4d5aaadd81c2adb12e247f1795c641b9e8. The SDK owner proved 17 JavaScript bridge cases, 11 original template cases and 4 Swift cases with actual macOS SwiftUI/WebKit compilation. Those are shared-SDK proofs; final GSD app and UI gates still require the newly built app. All 345 GSDKit files remain exactly the previously tested core manifest.
