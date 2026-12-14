# Workspace editor lifetime investigation — 14 December 2026

## Observed product failure

The original ordinary-task Calendar test fails while creating task B, before the Calendar checks begin. Task A is created and its native due-date switch works. Task B receives text, loses its draft state, and leaves an empty title with Save disabled. These runs do not accept Calendar persistence or close NEXT-VIZ.

| Source | Runtime outcome | Evidence |
| --- | --- | --- |
| Product app source `438231b` | Original case FAIL, XCTest 100.799s; Save for B is disabled | Prior [Calendar investigation](calendar-editor-investigation-2026-12-14.md) |
| Diagnostic `b3c25c9` | Same original case FAIL, native invocation 62.228s; 29 trace events | [Raw result](workspace-lifetime-20261214/b3/diagnostic-calendar-phone-en/result.json) |
| Diagnostic `18cd386` | Same original case FAIL, native invocation 57.578s; 30 trace events | [Raw result](workspace-lifetime-20261214/context/diagnostic-calendar-context-phone-en/result.json) |
| Candidate `8edfce7` | Same original case FAIL, native invocation 71.177s; 31 trace events | [Raw result](workspace-lifetime-20261214/identity/diagnostic-calendar-identity-phone-en/result.json) |

All four use the original selector `GSDCalendarPersistenceUITests/testCalendarLiveTaskActionsAndPreferencesSurviveColdRelaunch`, original test source hash `19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f`, and 1,800-second controller budget. No test action, assertion, timeout, fake database, demo data, account provider, or expected checkpoint was substituted. The ordinary guest store is file-backed; the read-only SQL observer records no checkpoints because the failure precedes them.

## Direct lifetime evidence

The b3 trace records one accepted Create action for B. Its nonempty draft disappears and two distinct empty editing-task IDs appear within about 0.3 seconds. The workspace generation and sheet request ID remain stable throughout. There is no second Create request, workspace disappearance, or binding dismissal during that replacement.

The 18cd extension records the actual sheet guard Bool and compact/regular context, with deduplication under the diagnostic writer lock. It reproduces the same replacement: `Ym3AezcGAyi-YJn6eBmVD` becomes nonempty, disappears, then `MBtDLDgKldSxN4lnpP9vb` and `Qv98Sy_ImVGsRrykr54b8` appear empty. The sheet context remains `allowed=true`, `compact`, under generation `7E861C8D-10D1-48F1-8C93-BB402706B2E3` and request `task-new-not-urgent-important`.

The initial workspace-appeared `allowed=false` occurs before its original session connection. It is followed by successful connection, and it is not a false sheet guard during the open editor. The deduplicated context event intentionally appears once when the tuple stays unchanged across A and B. Its absence later demonstrates no observed tuple transition; it does not assert that SwiftUI never reevaluated that closure.

[The original 18cd trace](workspace-lifetime-20261214/context/diagnostic-calendar-context-phone-en/routing-trace/trace-37074.jsonl) has 30 events, 7,133 bytes, SHA256 `340e1a4ab4458cbbf2022e9df930446d2cc34db77da8c610d89258b50121a8b3`. The b3 trace has 29 events, 6,844 bytes, SHA256 `4a1deb682d5ac1f491a1e0a73619b50b519db155e13b0742ab104149552d5bfb`.

This proves replacement of the editor draft lifetime while the workspace and sheet request remain stable. It also rules out an observed sheet guard/context transition as the cause in the 18cd run. It does not yet establish why SwiftUI replaced that lifetime.

## Rejected token-only candidate

Candidate `8edfce7db09d80a73ea3abb6b04d2ba71b3eae2c` changes one application file, `App/Workspace/GSDTaskWorkspaceView.swift` (+14/-8). Each accepted Open/Create action allocates a presentation UUID once, stores it in `WorkspaceEditor`, and uses it for the sheet identity. The same token remains stable across body evaluations. Request contents, task IDs, admission closures, guards, Save/dismiss, Store, Undo and SDK are unchanged.

The exact original case fails again. A and B have distinct stable presentation tokens, but B still loses its installed state: nonempty draft `DfSDodbZsmz-rr_9HQKKi` disappears, then empty drafts `bLmwKdUuCNf9Tz-8kkOPz` and `nX_Jk-t9yoeRc0hlqfF5z` appear. B retains presentation token `task-298F3FBF-9560-44C1-AA64-1CA460D5BE33` throughout. There is no additional Create, sheet guard/context change or binding dismissal.

The original XCTest action log places all three lifetime events inside the synthesis of B's typing event, before its first Save lookup; no Save tap occurred. An independent read of the original app stdout found no presentation, dismissal or keyboard callback inside the 21:26:07.510–07.790 UTC reset window. The earlier RTI warning is not established as the cause. The exact upstream/framework trigger remains unknown.

Thus a distinct item token alone is insufficient. Candidate `8edf` is rejected as the fix and was not merged. Its [31-event trace](workspace-lifetime-20261214/identity/diagnostic-calendar-identity-phone-en/routing-trace/trace-43625.jsonl) is 7,468 bytes, SHA256 `657679b96ecc0ae6b5b1fbf38e25d1ee45a08ae0bd609e0aa4e6361bcfbbdf91`. The original [test log](workspace-lifetime-20261214/identity/diagnostic-calendar-identity-phone-en/test.log) and [failure hierarchy](workspace-lifetime-20261214/identity/diagnostic-calendar-identity-phone-en/native-artifacts/calendar-phone-en/failure-calendar-native-state.accessibility.txt) remain byte-exact.

A separate app-only candidate, `d93315eb4f8dc693542d00d82c05467eb09a2018`, now retains the complete transient editor state in the admitted presentation and binds the view to it. This document does not accept that candidate. Its original Calendar run also failed after this evidence scope closed: the draft ID survived, but the saved title was incomplete. That later source and its receipts are separate; the rejected `8edf` and all earlier REDs remain intact.

## Source and binary attribution

The two diagnostic baselines and rejected candidate retain source and frozen Products independently. Source manifests verify all 1,837 entries. Original SDK `53492f1a3bdc837e8d507968326e5e803566cf4b`, Kit `5d2a8eb8d5fafb0797036e8dee0f9b2fcb71b381`, Xcode 27.0/27A266a, iOS 27.0/24A434 and both strict ad-hoc signature checks remain fixed. The current 18cd BFT succeeds in 15.579917s; its 932 frozen Products entries match the build outputs. The generated project and resolved package pins are unchanged.

The original 438, diagnostic `0a`/`fa54`/`b3`, 18cd and rejected `8edf` sources/binaries remain separately attributed. Candidate `8edf` BFT succeeds in 13.717150s, with 932 frozen Products entries; that build success does not change its native failure. A diagnostic pass would not retroactively change the original failure or accept the unrelated Rich scenarios.

## Physical closure and off-host preservation

The 18cd controller finishes at 21:05:45.323651 UTC. Independent readback at 21:08:15 confirms controller 36476, xcode 37008 and app 37074 absent, the owned simulator `71BD70FB-765E-4395-BC55-0ADC89BA7A85` Shutdown, SQL observer stopped, and source/SDK/Products unchanged. Its 4 GiB RAM/3 GiB NEW envelope is returned. [Physical closure](workspace-lifetime-20261214/context/calendar-context-physical-closure.json).

| Raw archive | Bytes | SHA256 | Independent full-content verification |
| --- | --- | --- | --- |
| `calendar-b3-diagnostic-20261214.tar.gz` | 26,273,398 | `79e9d337c7925eb63e6e17eeb79c756c8fa890e4606f540dba1eecdd79b68557` | 105/105 files, no missing/changed/extra entries |
| `calendar-context-diagnostic-20261214.tar.gz` | 28,039,642 | `ac0cec80904735be7ebc27d783948a95f867e59599ce62dcf6e5274504d7922b` | 109/109 files, no missing/changed/extra entries |
| `calendar-identity-diagnostic-20261214.tar.gz` | 26,783,149 | `dca4e95592a9b289a60560dacfa2a9d0a46f65ee77c4cd6bde487009f5f6b31f` | 110/110 files, no missing/changed/extra entries |

The full original xcresults and raw manifests remain in those archives on both M4 and the approved GCP workspace. This repository includes their small raw receipts, traces, test log and screenshots, plus the complete original manifests. The off-host copies are verified backups; they do not claim success for the separate encrypted archive route. Its earlier quota failure remains documented; a newer peer success does not establish an upload of these GSD archives. No source originals, simulator evidence or user data were deleted.


The `8edf` controller finishes at 21:26:14.895323 UTC. Independent 21:30:51 readback proves controller 43163, xcode 43551 and app 43625 absent, owned simulator `778DB014…` Shutdown and observer stopped. [Physical closure](workspace-lifetime-20261214/identity/calendar-identity-physical-closure.json) returns its 4 GiB RAM/3 GiB NEW allocation. Source checkpoint `checkpoints/8edf/source` verifies all 1,837 entries; frozen `Products-identity` is retained.

The independent `8edf` peer-review packet is retained at the approved GCP workspace under `daniel-evidence/gsd-workspace-peer-review/GSD-Calendar-8edf-Peer-Review-20261214.tar.gz`: 802,804 bytes, SHA256 `0aef5ded77b080b7305062d61a20c24267dc31fb2fbbcf572e796230cbb657f9`, all 9 manifest entries verified. It includes the original stdout gzip and the action/trace timeline. No extra native execution was performed for that source review.
