# Calendar and editor routing investigation — 14 December 2026

## Status and scope

The original full Calendar phone/English case failed on the frozen GSD application source \`438231b278a950e167aa026f7a5577fe8cf98993\`. It did not reach the Calendar screen or the six database checkpoints. The original Rich matrix remains **6/8 passing**. A separate, observation-only Rich run passed its one original iPad/English case; this does not close either original failure.

This change preserves the actual results, original controller bindings, source/product manifests, and a bounded routing trace. It changes no application code, SDK pin, test selector, assertion, deadline, account admission, database contract, release configuration, or acceptance status. All times below are UTC unless explicitly marked otherwise.

The product merge of PR8 (\`c66c39e29fdd3c6973c2b37e0d5129cf51ad2cc9\`) has the same tree as source438. Subsequent documentation and cloud changes are not a reason to misattribute the native binary: these receipts continue to name the source that was actually built.

## Original full Calendar case

| Item | Actual binding or result |
| --- | --- |
| Application source | \`438231b278a950e167aa026f7a5577fe8cf98993\` |
| Shared Kit pin | \`5d2a8eb8d5fafb0797036e8dee0f9b2fcb71b381\` |
| Hanlin SDK pin | \`53492f1a3bdc837e8d507968326e5e803566cf4b\` |
| Original test | \`GSDCalendarPersistenceUITests/testCalendarLiveTaskActionsAndPreferencesSurviveColdRelaunch\` |
| Test source SHA-256 | \`19769cc7f487f994832749d8d6e58b7fa2f479f0192fb34b7091689971e32c2f\` |
| Native profile | phone / English, fresh owned iOS 27.0 simulator |
| Controller deadline | Original 1,800 seconds |
| Entry | 19:04:28.964 |
| Controller terminal | 19:07:45.245 |
| XCTest result | **1 failed**, 100.799 seconds |
| xcodebuild result | exit 65, 110.178 seconds, no timeout |
| Reached database checkpoints | zero |
| Cleanup | SQL observer stopped; owned simulator retained in Shutdown |
| Result SHA-256 | \`c4eaabf88e8b157ac2eb71bd5d6bd23c07a4dafd6b261208c2d7ffd6faa16090\` |

The recovered full controller and its source-dependent adapter retained the original selector, ordinary UI creation of three guest tasks, six read-only SQL checkpoints, nine checks, and cold relaunch. No demo seed, in-memory database, direct database write, personal account, fake synchronization acknowledgement, or alternate selector was introduced.

Task A was created and saved through the original interface. Its due-date switch changed from off to on and the edit saved. During task B creation, XCTest found the title field, tapped it, and completed the original \`typeText\` action. The next original action failed because \`editor-save\` was not enabled and touchable.

The final accessibility hierarchy and screenshot agree: the title field shows its empty placeholder, no keyboard/caret is visible, and Save is disabled. The previously saved task A and its date remain visible behind the sheet. The failure is therefore before Calendar acceptance, not a failure of one of the later calendar persistence checks.

- [Original result](ui-diagnosis-20261214/calendar438/acceptance-calendar-phone-en/result.json)
- [Original native log](ui-diagnosis-20261214/calendar438/acceptance-calendar-phone-en/test.log)
- [Native observation](ui-diagnosis-20261214/calendar438/native-artifacts/calendar-persistence.json)
- [Failure screenshot](ui-diagnosis-20261214/calendar438/native-artifacts/failure-calendar-native-state.png)
- [Failure accessibility hierarchy](ui-diagnosis-20261214/calendar438/native-artifacts/failure-calendar-native-state.accessibility.txt)
- [Original test activities](ui-diagnosis-20261214/calendar438/calendar-original-activities.json)

### What the original log establishes

The exported original app stdout is 11,949,869 bytes with SHA-256 \`b7639bae4a8170b5284119a263ff114c9fdc7bff9f4f5f35d49a3f1c878f0f54\`. Its retained location is under the Mac1 Calendar root's \`triage-calendar-original-diagnostics\` directory. The export receipt is included; the large raw diagnostic log remains preserved separately.

For the second task:

- The title tap began at approximately 19:07:37.099.
- The original accessibility stream reported keyboard focus at 19:07:37.975 and 19:07:38.019.
- The keyboard input synthesis ran approximately 19:07:38.024–19:07:38.727.
- The pre-input Save accessibility object was \`AX4785301344.440\`. At 19:07:39.830 the Save object was \`AX4589023104.522\`, and the final title was empty.

This shows that the accessibility subtree changed across the input interval. It does **not** establish which SwiftUI state owner or view lifetime caused the change. No original source-level routing trace was present. A remote text input session warning is not proof of causation. No WebContent crash was found in this Calendar log; no memory or out-of-memory diagnosis is claimed.

### Account admission review

The current source explicitly admits a validated guest identity: signed out, no user identifier, and no pending progress/account switch. A revoked or unresolved account does not become a guest. Existing admission tests cover guest creation and the canonical store/outbox path.

The empty title observed at failure is sufficient to keep the original Save guard disabled. No account or save guard was loosened to make the test pass. The remaining investigation concerns editor lifetime and input/focus ownership.

## Separate Rich routing diagnostic

The original Rich iPad/English failure remains preserved in the earlier 6/8 matrix. The observation-only branch \`0a9719c0bb5db8ce57b88dc2f908f1e2c2084068\` was built separately and ran the same original mixed-content iPad/English selector once, with its original 600-second case budget.

| Item | Actual result |
| --- | --- |
| Diagnostic BFT | exit 0, 427.266 seconds |
| Original case on diagnostic binary | **1/1 passed**, 218.012 seconds |
| Native entry | 18:26:41 |
| Native terminal | 18:31:37 |
| Owned simulator | shutdown and deletion returned 0 |
| Routing trace | 45 events, 10,284 bytes |
| Trace SHA-256 | \`d5dabc258685e9974d0e376604bc1da1811a66f7f93ef89267d93c5d6fa35bb5\` |

The trace observed one initial create command, a successful save, dismiss, the root editor binding clearing, and the existing queued-presentation dismissal callback. It did not reproduce the unexpected blank composer. A single diagnostic pass cannot establish a fix for an intermittent original failure; no duplicate run of the same passing diagnostic was treated as new acceptance.

- [Diagnostic summary](ui-diagnosis-20261214/root-routing0a/acceptance-rich-routing-diagnostic/summary.json)
- [Exact selector result](ui-diagnosis-20261214/root-routing0a/acceptance-rich-routing-diagnostic/ipad-en/1.json)
- [Owned native receipt](ui-diagnosis-20261214/root-routing0a/acceptance-rich-routing-diagnostic/ipad-en/receipt.json)
- [Bounded event trace](ui-diagnosis-20261214/root-routing0a/acceptance-rich-routing-diagnostic/ipad-en/routing-trace/trace-93358.jsonl)
- [Diagnostic controller](ui-diagnosis-20261214/root-routing0a/diagnose-editor-routing.py)

The Rich iPhone/Hebrew missing-table failure has separate original evidence of a WebContent process crash before Add. Daniel owns that SDK investigation. It must not be conflated with the host root-routing hypothesis or this ordinary Calendar input failure.

## Workspace-specific diagnostic preparation

Calendar creates its tasks through \`GSDTaskWorkspaceView\`, whereas the earlier Rich diagnostic used the root palette. The new branch therefore adds observation at the Workspace editor owner as well as title-empty, focus, compact layout, detent, and editor lifetime transitions. The diagnostic records identifiers and booleans, not task titles or document content. Each process is bounded to 96 events and a 192 KiB file.

Source \`fa54d40dc0463e52bf7c5b35144f940d9c36fc6b\` built successfully: exit 0 in 322.042 seconds. Its original diagnostic gate was tied to the Rich launch path, so **no Calendar trace from fa54 is claimed**. No native Calendar test was entered on that binary.

Before applying the follow-up gate, all 1,837 tracked source entries and all 933 product entries were preserved in a separate copy-on-write checkpoint. The products manifest is \`3e3d631255e483d2c6cc8e553390526aa609e4351bb06daded37ff3999009a4e\`. The original source438 and source0a directories and binaries were not changed.

The reviewed successor \`b3c25c953f7e6b657bd458195fbf801f13ad82db\` adds a fail-closed DEBUG Simulator activation path. It requires an explicit diagnostic flag, the original fresh-simulator flag, and equality between the expected owned UUID and the app's actual \`SIMULATOR_UDID\`. It does not add a demo launch argument or change database selection. Freshness must be demonstrated by the original \`OwnedDevices\` creation receipt; a flag alone is not proof.

The b3 source passed 1,837-entry verification and Swift frontend parsing. Generated project and dependency inputs stayed unchanged. Its first BFT capacity check at 20:13:42 refused before creating a process: approximately 13.96 GiB available versus 21.75 GiB declared combined demand. This refusal is preserved and is **not** a build failure or a completed native run. The 6 GiB / 6 GiB build envelope was not reduced to obtain admission.

- [fa54 preservation receipt](ui-diagnosis-20261214/workspace-routing/checkpoints/fa54/preservation-receipt.json)
- [fa54 BFT result](ui-diagnosis-20261214/workspace-routing/checkpoints/fa54/bft-result.json)
- [b3 source preparation](ui-diagnosis-20261214/workspace-routing/b3-preparation-result.json)
- [Original Calendar controller and adapter](ui-diagnosis-20261214/controllers/calendar438_full_native.py)
- [Diagnostic controller derivation](ui-diagnosis-20261214/controllers/calendar-b3-controller.diff)

## Source count and backup attribution

The original source438 native manifest contained 1,820 entries, including three symlinks. The later complete Git manifest contains 1,834 entries. The difference is exactly 14 tracked documentation files; common source bytes match. The included scope receipt records all paths and hashes, so the larger count is not presented as a different application build.

The original eight Rich xcresults were copied off host as a 137,513,518-byte archive with SHA-256 \`62cbdd759992c09d65f0c1744113a6ad50bfa97bb046f158a613ed4d4839978b\`. Independent verification streamed all **448/448 expected file entries**; no missing, mismatching, or extra xcresult files were found. This preserves both passing and failing results.

The encrypted development archive operation is a separate failed operation: its retry returned Google Drive quota errors. The verified off-host copy is not described as successful encrypted archival. No quota, permission, authentication, billing, or production setting was changed.

This small investigation packet was copied and independently verified off host: 42 files, 2,265,063 uncompressed bytes, archive SHA-256 \`d17e4490b909cbed45e109df6b3ad4d6b46c6975f49b95a5779a2ebeaee9ed8e\`. \`MANIFEST.json\` records original paths, lengths, and hashes.

- [Source count scope receipt](ui-diagnosis-20261214/calendar438/source-count-scope-receipt.json)
- [Investigation evidence manifest](ui-diagnosis-20261214/MANIFEST.json)
- [Investigation off-host verification](ui-diagnosis-20261214/ui-diagnosis-offhost-verification.json)
- [Original Rich off-host content verification](ui-diagnosis-20261214/rich-native-offhost-content-verification.json)

## Next causal check

Run the reviewed b3 diagnostic only after its actual BFT, exact product binding, and a fresh capacity check succeed. Keep the original Calendar test source, selector, 1,800-second budget, ordinary guest store, and database observer. Collect the bounded trace from the owned fresh simulator before shutdown. A trace activation failure stays a failure; it does not justify changing the store or the test.

Use those observations to distinguish a replaced editor, a presentation-owner transition, or lost text input/focus. Only a source cause supported by the original evidence and diagnostic observation warrants a product change. Neither Calendar nor RICH-05 is accepted by this preservation commit.
