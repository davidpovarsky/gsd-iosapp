# Native multiwindow scene routing

Requirement: QL-11-PARALLEL, task `1221095796301387`. Candidate base: `8ca80385e9df5333af898905268b9f1fe5d0072b`. This is a source proposal. Apple compilation and the actual multiwindow acceptance remain **NOT_RUN**.

## Problem and boundary

The existing app declares a `WindowGroup`, but its source `project.yml` and the retained built c586 simulator Info.plist lack the multiple-scene declaration. Several menu, Help and deep-link actions also broadcast to every `ContentView`. Opening more scenes without changing those callers would duplicate delivery, while each root's launch task would repeat shared startup.

The candidate enables actual iPad and Mac Catalyst scenes using the existing SwiftUI window group. It retains one application database, `TaskStore`, session, sync engine/coordinator, reminder service, share drainer and watch/widget services. Each window keeps its existing palette, navigation, editor and Undo presentation state. There is no new persistence, synchronization or draft engine.

Only `project.yml` declares the scene capability and the reminder user-activity type required by `onContinueUserActivity`. XcodeGen must later generate the Info.plist and project; neither generated file is hand-edited. The deployment target remains the existing iOS/Catalyst 27 target.

## Window and command behavior

- New Task keeps Command-N. New Window uses Command-Shift-N and is separately reachable in Settings when `supportsMultipleWindows` is true.
- The existing scene delegate records the actual `UISceneSession.persistentIdentifier`. Its `ObservableObject` is provided to the scene by `UIApplicationDelegateAdaptor`.
- A cold or warm shortcut queues on that actual delegate. It waits for its own root rather than broadcasting or guessing another scene.
- Catalyst commands consume that root's keyed `focusedSceneValue`. Commands that require a root are disabled when none is focused. Dashboard navigation, Settings Help and feedback delivery stay in their containing scene.
- A known-scene request waits while that scene has an editor, palette transition, About/Help/What's New sheet or asynchronous task lookup in progress. The original dismissal and Save/Cancel/discard paths make it eligible again. The queue does not replace a dirty draft.

## App Intent and legacy delivery

`OpenGSDIntent` adopts `TargetContentProvidingIntent`; the root handles it with `onAppIntentExecution`. `openAppWhenRun`, its parameters, dialog and all other App Intent/account/dependency behavior are unchanged. SwiftUI selects a scene before `perform()`. A root with an active editor does not offer itself for external activation, so the system can choose an eligible scene or create one.

The previous `perform()` call to global `DeepLinkHandoff.open` is removed. There is one current scene-targeted delivery path. Existing unresolved `pendingDeepLinkURL` data is still supported: only a single active content scene can claim it, and only while that root is idle. If several or no scenes are eligible, the persisted request remains. A successful claim clears it once. Closing another window must not replay it.

Reminder opens use a separate native scene request. The original inbox notification and cold-root attachment obtain only the pending request UUID. A shared last-request identity coalesces several windows' wakeups into one `UISceneSessionActivationRequest`. UIKit uses its user activity and target-content identifier to select an eligible existing or new scene. Only the selected root queues that UUID, then calls the unchanged `consumePendingOpen(matching:)` and `resolveOpen` account/dataset lease. The activity contains no task data or account credentials. An old UUID cannot consume a newer request.

On a device that cannot open multiple windows, the existing scene remains eligible and its normal route queue waits for the editor to become idle. An activation error is logged and leaves the original request pending; a later actual scene activation or root attachment can request delivery again. Delivery records a weak association with the actual recipient scene and UUID. If that scene disconnects before consumption, its matching claim is released and the still-current UUID is submitted for native selection again. A later genuine root/scene event may also recover a deallocated recipient. There is no timer retry loop, arbitrary first-connected-scene selection or conversion of a scoped reminder into a raw task URL.

## Shared startup and background ownership

An app-owned `GSDAppStartup` retains one unstructured task. Window tasks await it but do not own or cancel it. The original store, seed, share drain, signal registration, widget/watch setup, sweeps and badge sequence remains in the same order. The keychain-change observer is installed once for the app lifetime.

On iOS, startup and its token-change drain take the existing `BackgroundDatabaseWindow` lease. The lease shares the original database owner count; it prevents aggregate background suspension from closing database access while an awaited operation still owns it. Its `defer` returns ownership and lets the original suspension rule apply. This is database-access ownership, not a new OS background-execution entitlement or a guarantee that the process survives suspension. Catalyst retains its existing no-database-suspension exception.

App `scenePhase` handling lives on the `Scene`, outside individual window lifetimes. A background transition during startup leaves the launch trigger pending. Foreground resumes the existing database/session path first. After initialization finishes in an eligible active phase, the coordinator receives exactly one launch trigger. Later genuine aggregate foreground transitions use the original foreground path; opening another window alone does not start another cadence/SSE lifecycle.

## Draft, save and close boundary

The original editor, merge, account, Save/Cancel and Undo logic is retained. Closing one scene must not discard another scene's in-progress draft. An accepted save must remain readable from another or a reopened window. A cancelled edit must not write.

Persisting an unsaved rich draft after destruction of its own OS scene is not existing behavior established by this change. It is not silently added or claimed. Any broader restoration requirement needs its own editor-state design and original acceptance, without weakening the saved-edit and independent-window cases here.

## Required acceptance

Every row below is **NOT_RUN** for this candidate. These are additional focused cases, not replacements for the original QL-11 assertions or existing App Intent, editor, account and background-database cases.

| Case | Action | Required observation |
|---|---|---|
| MW-01 | Generate and build iPhone, iPad and Catalyst with the existing toolchain. | The built app contains the multiple-scene declaration; new SwiftUI/App Intent APIs compile; generated files match source. |
| MW-02 | Open 2, 3 and 4 windows using the reachable action. | Distinct real session identifiers or independent OS geometry, rather than a count of XCUI overlay Window nodes. |
| MW-03 | Change focus between roots and invoke New Task, Find, quadrant/navigation, Help, About, What's New and Sync Now. | Only the intended root handles each action; Command-N remains New Task and Command-Shift-N opens a scene. |
| MW-04 | Deliver cold and warm quick actions, URLs and Spotlight selections to a named scene. | Each request is handled once by that scene, including before its root initially attaches. |
| MW-05 | Invoke Open GSD with several windows, then while all existing roots are editing. | One system-selected or new scene handles the intent once; original intent dialog, account/dependency and `openAppWhenRun` behavior remain. |
| MW-06 | Place an unresolved legacy route with zero, one and multiple eligible roots. | Ambiguity preserves the request. A single idle root claims it once, and later close/reopen does not replay it. |
| MW-07 | Queue routes while a draft, palette transition, About/Help/What's New sheet or task lookup is active, including arrival during dismissal. | No dirty editor is replaced and no competing root presentation is requested. Original dismissal/Save/Cancel/discard completes before the next route is consumed. |
| MW-08 | Resize 2/3/4 scenes with different drafts and Undo offers; cancel one. | Original compact/regular presentation, dirty checks and per-window Undo identity remain; other drafts are unchanged. |
| MW-09 | Close the first window during an awaited startup step while another remains. | Shared startup completes once; seed, signal registration, watch/widget setup and launch do not repeat or inherit the closed view's cancellation. |
| MW-10 | Background the app during seed/drain/sweep, then foreground before initialization finishes. | The original database lease remains owned through awaited work; no unprotected database access or premature coordinator start; exactly one launch follows completion in the active phase. |
| MW-11 | Finish startup while backgrounded, then foreground; also background one scene while another remains active. | Launch stays pending until aggregate active. Database/session resume precedes launch; one background scene does not suspend the still-active app. Catalyst's existing exception remains. |
| MW-12 | Save and close a presenting scene, then reopen; exercise same-row conflict and stale Undo cases across windows. | Accepted identity/content persists, cancellation makes no write, and original conflict/Undo refusal assertions remain exact. |
| MW-13 | Exercise signed-out, account-switch, unavailable-database and isolated demo branches. | Existing account gates and demo isolation remain; unavailable/demo-home roots do not start ordinary services. |
| MW-14 | Tap a reminder with 2/3/4 active roots, with all editable roots busy, and on a single-window device; also switch account, deliver an older UUID or close the selected scene before consumption. | One native-selected scene handles the matching pending request once through the original account/dataset lease. Dirty editors remain intact; stale IDs do not clear a newer request. Activation failure retains pending data, and the selected scene's real disconnect releases only its matching delivery claim. |

No current c586 acceptance is relabeled as acceptance of this candidate. No existing Lorvex timed campaign, shared SDK pin or native source is changed.

## Native API references

- [Observable scene delegates](https://developer.apple.com/documentation/swiftui/uiapplicationdelegateadaptor)
- [Session identity](https://developer.apple.com/documentation/uikit/uiscenesession/persistentidentifier)
- [Scene-focused commands](https://developer.apple.com/documentation/swiftui/view/focusedscenevalue(_:_:))
- [TargetContentProvidingIntent](https://developer.apple.com/documentation/appintents/targetcontentprovidingintent)
- [onAppIntentExecution](https://developer.apple.com/documentation/swiftui/view/onappintentexecution(_:perform:))
- [SwiftUI app-intent scene delivery](https://developer.apple.com/videos/play/wwdc2025/275/)
- [Native scene selection from a role and user activity](https://developer.apple.com/documentation/uikit/uiscenesessionactivationrequest-swift.struct/init(role:useractivity:options:))

These references support the selected API roles; they do not replace compilation or actual scene acceptance.
