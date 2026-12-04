# GSD live task visual dashboard

## Goal

Keep the existing Hanlin task dashboard current after edits in any app surface, and let users open each bucket's actual tasks in the original shared workspace. Preserve surviving tasks when reopening a saved workspace after one selected task is deleted.

## Source and ownership

The public branch starts at 8c6a64423cdc04e18aa196c2798d3773d55f1806, whose source tree equals the tested local de7692b2d62f76f5c5df89080893c06e85307906 base. Store, schema, cloud, original SDK, acceptance fixtures and release lanes stay with their current owners. This patch owns the dashboard projection, consumer display, workspace-request restoration, app account-phase admission and focused consumer tests.

## Behavior

- Reuse the current get_dashboard calculation, with one shared typed projection for the tool and display.
- Observe TaskStore.tasks for current values; a provider result requests the view but never becomes a second task store.
- Bucket navigation uses current canonical IDs and existing workspace actions.
- Restore a partially deleted selection without recreating missing tasks. An all-missing explicit selection remains unavailable; nil and intentional empty selection retain their original meaning.
- No new task engine, persistence layer, upstream edit, or AI request is needed for refresh.

## Acceptance

1. Show a dashboard through the original agent and tool pipeline, mutate task completion and Saved placement, and verify metrics update without another provider call.
2. Reopen partially deleted selection and verify surviving tasks are editable and missing tasks remain absent.
3. Verify exact existing metric semantics and every bucket-to-task mapping.
4. Run only new and affected adapter tests; native product acceptance and release remain separate.

## Progress

The first two regression cases compiled against unchanged de769 production: two tests failed on ten expected behavioral assertions. With 2344314, all thirteen focused cases passed on Mac2 with the original d65 Hanlin SDK: four new dashboard tests, eight original workspace cases and the original all-missing restoration case. The original native UI and release lane was not rerun. App consumer compilation remains a separate gate.

## Calendar consumer follow-up

The shared Kit 402f7c adds calendarPresentation to TaskWorkspacePresentationState. The current GSD preference validator reconstructs that state without forwarding the new value. The new acceptance fixture compiles the exact production preference file with the original shared package, and checks calendar reopen, live bindings with account isolation, legacy defaults and date normalization. Only this additive forwarding and the coordinated dependency adoption are in scope. No task date, database or account service is changed.

## Calendar fixture evidence and reproduction

The three calendar cases compiled against the unchanged GSD preference file and
the actual shared Kit 402f7c. They failed on nine lost-state assertions. Forwarding
the calendar value through the shared initializer in 1806311 made all three pass.
This also retains the existing Board and Timeline values, defaults old records,
normalizes invalid dates, and rejects a calendar write from a stale account lease.

Use a new macOS 26 Swift package with tools version 6.2. Its
GSDWorkspaceCalendarConsumer library target must compile an exact copy of
App/Workspace/GSDTaskWorkspacePresentationStore.swift and depend on the original
TaskVisualizationKit product at 402f7c1187fb9c9c3db26050c6a7272628e91a96.
Its test target compiles Acceptance/GSDWorkspaceCalendarPreferencesTests.swift.
Use an independent scratch directory and run:

```sh
swift test --package-path "$FIXTURE_PACKAGE" --scratch-path "$FIXTURE_BUILD" \
  --jobs 1 --filter GSDWorkspaceCalendarPreferencesTests
```

The fixture uses a fresh owned UserDefaults suite per test, removes only that
suite, and compares a new preference-store instance against the persisted state.
It does not claim process-cold UI acceptance or actual account-service execution.

## Dependency adoption

The initial calendar consumer uses Kit 402f7c, with all other resolved remote dependencies
unchanged. The original XcodeGen generator also synchronized the already-declared
GSDWatch AppIntents framework dependency into the generated project. No Watch
source, signing identity, build number, Info.plist or original SDK was changed.

## Hanlin account-phase admission

The app derives conversation availability from the original
GSDTaskWorkspacePresentationAccount validator and the live SessionStore. Sign-in,
pending account choice, fresh-account application and an unresolved signed-in
owner cannot fall through to a guest conversation. The native provider fixture
uses the same admission check.

The UI observes the original account fields. Its willSet callback revokes the
current admission immediately and calls the original assistant cancellation path.
A new generation is issued only after reading the settled account. Returning to
the same account does not revive an earlier send, restore, approval, dashboard
button or workspace callback. Repeated cancellation drains remain ordered before
the original private history is reopened.

An expanded workspace carries its immutable admission with its request, including
the original task IDs. It continues observing the account while the full-screen
cover hides the assistant. Inline and expanded workspace actions check the same
admission before dispatch; opening an editor checks again after fetching its
canonical task. Other app entry points retain their existing default behavior.
This UI gate does not roll back a write already dispatched into TaskStore.

### Focused account-phase evidence

The original scope formula was extracted without changing behavior in bec21d0.
Three cases compiled against the real original SessionStore and failed on nine
unavailable-scope assertions. The fix in c421f75 passed all four focused cases:

- Held same-account sign-in, unavailable scope, irreversible old-lease revocation,
  and restoration of the original saved workspace selection.
- Pending different-account choice and suspended fresh-account resolution,
  including both successful application and failed local erase.
- Stable guest availability and rejection of a signed-in state without an owner.
- A live original Hanlin SDK turn with pending write approval. After
  account A -> unresolved -> account A, the old authorizer and approval remain
  revoked, the new conversation restores normally, and no task is written.

The run took 11.96 seconds including incremental compilation. The new fixture
uses an intercepted URLSession, synthetic credentials, an in-memory token store,
the real AuthService and SessionStore, the original private conversation store,
and the original Hanlin engine/session/host. It never contacts a real auth
endpoint, writes Keychain or starts sync.

For reproduction, create an owned macOS 26 package with tools version 6.2. Its
consumer target compiles exact copies of:

- App/GSDHanlinConversationAdmission.swift
- App/Auth/SessionStore.swift
- App/Auth/KeychainTokenStore.swift
- App/Workspace/GSDTaskWorkspacePresentationStore.swift
- Acceptance/GSDHanlinConversationAdmissionSyncFixture.swift

Define GSD_HANLIN_ADMISSION_FIXTURE for that target. The compile-only SyncCoordinator
shape traps every method; the real SessionStore is instantiated with coordinator
nil. Depend on GSDSync/GSDWire from GSDKit, GSDHanlinAgent and the accepted shared
TaskVisualizationKit source. The test target adds GSDStore and
HanlinAgentCore/HanlinChatCore/HanlinHostContracts from the original generated
Vendor/HanlinSDK package root, and compiles
Acceptance/GSDHanlinConversationAdmissionTests.swift.

```sh
swift test --package-path "$FIXTURE_PACKAGE" --scratch-path "$FIXTURE_BUILD" \
  --jobs 1 --filter GSDHanlinConversationAdmissionTests
```

A first fixture setup pointed at the nested SDK package instead of its original
generated root and failed dependency resolution before compiling tests. That
setup failure is retained separately. The successful run uses the unchanged
original d65 SDK installation and the correct generated package root.

## Native consumer evidence

The generic unsigned iOS Simulator Debug build of 25d9a15 with Kit 402f7c passed
for both simulator architectures in 378.61 seconds. All 1,585 tracked input hashes
were verified before the build and unchanged afterward; the original SDK
installer check passed. This was a compile-only build, with no simulator launch,
native UI suite, distribution or signing action.

The final coordinated adoption advances only the shared Kit to
1872b87ca5fb433617f281e39e929a29ddec650d. The original generator adds the new
admission helper to the app target; the resolver leaves every other remote
dependency unchanged. Source-bound final consumer build receipts are retained
with the project acceptance evidence. Native product tests, release acceptance
and already-owned long-running checks remain with their existing owners.
