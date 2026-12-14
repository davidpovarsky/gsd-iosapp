# Saved on iOS

## Goal and authority

Implement the approved Saved behavior from the web app and the owner's request
for the iOS follow-up: short notes, return to matrix and bidirectional web sync.
The approved design covers this spec, plan and implementation in one pass.

## Inputs and outputs

- Add optional `Task.savedAt: Date?`, persisted on existing task rows and carried
  as `savedAt` in backups and `saved_at` in PocketBase. Missing means active;
  return writes an empty wire string to clear placement remotely.
- Move an incomplete task to Saved with its identity, notes, dates, flags, tags,
  subtasks, recurrence and dependencies intact. Reject a running timer.
- Expose Saved in iPhone Browse and the regular-width Library sidebar. Search
  titles and notes, edit short notes in the existing description (600 UTF-16
  units, matching web), and return after reviewing quadrant and optional date.
- Keep Saved outside the matrix, active smart views, analytics, widgets, badges,
  reminders, Spotlight active suggestions and active App Intent results. Retain
  the full stored graph for dependency checks, backup, reset/import and sync.

## Constraints and edge cases

- Offline-first; sync remains optional. No new backend schema or production
  mutations. The deployed additive Saved field is already available.
- Save and return are placement transitions, never completion or deletion; no
  recurrence is spawned. Completion and timers require return to matrix first.
- Read current stored state before transitions and note writes. Do not resurrect
  deleted rows or overwrite unrelated edits made through web sync. Ordinary edits
  must retain current Saved placement. Handle stale editors and remote returns.
- Preserve Saved in trash/restore and JSON round trips. Migrate existing local
  data without changing records. Saved prerequisites continue to block work.
- Use existing SwiftUI navigation, colors, typography, error handling and isolated
  demo/test infrastructure. Respect Dynamic Type, Reduce Motion and VoiceOver.

## Out of scope

Long-form notes, new organization systems, Android changes, App Store upload,
production data probes and unrelated refactors.

## Acceptance criteria and test stubs

1. Legacy tasks and databases migrate as active; saved tasks survive restart,
   backup, restore and trash. Model/store/migration/backup tests.
2. Saving and returning preserve context and enqueue the corresponding sync
   payload; invalid/stale actions fail safely. Store transition and timer tests.
3. Native notes obey the web limit and change only description on the latest
   row. Empty, Unicode, over-limit and concurrent-edit tests.
4. Active surfaces omit Saved; dependency checks retain Saved prerequisites.
   Filter, analytics, reminder, widget and mutation tests.
5. Web wire payload -> iOS pull -> native notes/return -> outgoing web-compatible
   payload retains identity and placement. Mapper, pull/push and cross-client
   fixture tests, plus a disposable local PocketBase round trip where available.
6. A native UI walk saves a task, edits notes, finds it, returns it to the selected
   quadrant and observes the same identity. Verify iPhone/iPad light and dark,
   compile Mac Catalyst, and capture fresh simulator evidence.

## Task workspace extension — 2026-11-25

Authorized by the owner's current request to plan, implement, integrate and deliver both apps to TestFlight. This is a non-trivial UI/host integration; the parent coordinator owns shared-kit implementation, native verification, branch integration and releases.

Goal: show and edit the existing GSD tasks in interactive graph, quadrant board, due-date timeline, dependency network and table views. The same native view must be reachable from app navigation and Hanlin tool results.

Input/output: existing TaskStore snapshots and stable task IDs; all changes call TaskStore's mutation methods. A read-only show_task_workspace tool validates its mode and selected IDs and supplies presentation intent. Explicit selections include prerequisite closure. Omitted IDs mean all current matrix tasks, including future additions. Saved prerequisites remain visible and read-only; their actual state still blocks dependents.

Constraints: no second task database; no model or sync migration; no copied upstream source; external SwiftPM package pinned to a revision; preserve existing tab indices and adaptive-navigation continuity; English/Hebrew labels. GSD's recurrence parentTaskId is not a dependency or a hierarchy. The board moves tasks between real quadrants. No fabricated in-progress status or planned/start date.

Edge cases: missing or deleted selections; cycle/self/missing dependency rejection; Saved references; duplicate selections; empty databases; action failures; concurrent updates; successful completion followed by recurrence; due-date edits preserve other fields.

Acceptance:
- Workspace opens on iPhone and iPad and carries through compact/regular transitions.
- Open/create uses the normal editor. Completion, quadrant moves, due edits and dependencies persist through TaskStore and enqueue through the existing sync path.
- References preserve true blocking state; selected graph is live after later mutations.
- Hanlin can request any supported presentation; failed or invalid tools do not replace a successful workspace with fabricated data.
- Focused unit tests verify selector semantics and actual repository mutations; a simulator UI flow opens workspace, completes a real seeded task, verifies completion in an alternate view, and opens the normal editor.
- Root runner must compile, run the declared tests and native UI acceptance before release. No build/upload is claimed by this source implementation lane.

Out of scope for this lane: shared TaskVisualizationKit implementation, production account changes, build-number allocation, SDK update and TestFlight publication (owned by coordinator).

## Task and reminder rich content — 2026-11-29

The owner approved full implementation and TestFlight delivery for both apps, including original Hanlin SDK reuse. This non-trivial extension follows that standing approval. The GSD app-code owner implements this host; the coordinator owns cloud deployment and release; the SDK owner supplies the original renderer/editor.

Goal: a task's own content, including a task opened from its reminder, contains mixed text, cards, checklists, editable tables, charts and forms rendered by the original Hanlin SDK. The existing five collection views stay available. GSD reminders are notifications of canonical Task records, not a separate content model.

Input/output: optional Task.richContent stores the SDK's versioned JSON as an opaque string, preserving GSDModel's zero-dependency boundary. description remains the readable legacy/search/notification fallback. SQLite migration adds the same nullable field to active, archived and deleted tasks. Backups and sync carry the document and interactive state. Wire rich_content absent preserves a known document, empty explicitly clears, and nonempty carries exact JSON. Queued pushes read the live row's content pair so old queued payloads cannot strip newer rich data.

Manual composition uses the original SDK's friendly insertion/editor controls and live renderer. The main task editor owns a draft until Save; content participates in change/discard/undo behavior and stale-row merging. Original SDK action callbacks are bound to the current task identity and an explicit action allowlist, then use TaskStore for completion, snooze, priority and timer actions. Opening a reminder uses the existing account/dataset-validated route to that same content. AI tools author mixed SDK source through the host, with original SDK validation and existing user approval policy.

Constraints: offline-first; no second task database or renderer; no raw JSON required in the UI; no copied upstream components; original SDK pinned; unsupported/malformed/future rich documents remain intact with legacy fallback; existing plain notes migrate lazily without changing text; no native job or cleanup outside coordinator resource ownership. Source/state/document bounds come from the original SDK constants.

Edge cases: old backups and old databases; absent versus explicit empty wire fields; concurrent completion/notes edits; a deleted task while an editor is open; task duplication/recurrence with independent rich state; invalid document/version; legacy notes-only edits; wrong-document and unsupported actions; saved/archive/trash transitions; notification tap after account change.

Acceptance and verification:
- Model/store/wire tests prove migration, byte-preserving JSON round trips, whole content-pair merging, disk reopen, outbox, backup, archive/trash restore, and reminder metadata retention.
- Agent tests prove valid original SDK document generation, AI author/edit, canonical actions, identity/action rejection and bounds without mutating a task on validation failure.
- Native iPhone/iPad English/Hebrew scenarios insert/edit mixed content through friendly controls, interact, save/reopen, launch from the actual task/reminder route, and verify canonical completion. Existing collection/native/system gates remain mandatory.
- Coordinator integrates the exact SDK revision and host commit, executes required native/release gates, signs and uploads the new TestFlight build. No release success is inferred from source edits.

## Rich content upgrade correction (2026-11-29)

The owner-authorized rich-content rollout also requires the tri-state body and
contract-5 backfill described in [the scoped spec](../docs/2026-11-29-rich-content-backfill.md).
Its constraints and acceptance cover pending writes, archive/trash movement,
restores, opaque future documents, explicit clears and concurrent local edits.

## Original Flow footer and Hanlin placement — c301f032, 2026-12-08

Non-trivial UI contract, authorized by the owner's continuous completion instruction and root's explicit shared Kit/GSD handoff. Goal: retain the original full canvas and its selection footer while placing the original launcher above the measured footer. Actual RED is clean ffd/c26 receipt cd74232d: original containment158 passed; original full-canvas163 failed779.5<789.0. No assertion/deadline changes.

Inputs: original Kit callback reports global footer CGRect, default nil; GSD main Workspace alone opts in, owner-scoped per window and actual compact-tab selection. Output: original launcher bottom padding calculated from unshifted overlay container, actual size, footer frame and physical pixelLength. Existing24/100 base padding remains the nil/no-conflict default.

Constraints: original footer/canvas/scroll safe-area/List margins, original Hanlin SDK, task actions/IDs/store and c26 overlay math stay unchanged. No extra launcher, clipping, fixed footer heights or parallel renderer. Clear retired owner/route/account state; remeasure selection-height, RTL/window movements and resize. Chat/expanded cards stay outside main placement reporting.

Edge cases: inactive compact tab, returning to Flow, adaptive root replacement, other physical column, invalid/unmeasured frames, already-clear compact base and insufficient space. Bounded lift preserves full launcher size; impossible clearance remains a visible limitation, not a claimed pass.

Acceptance: nine exact helper XCTest cases for retained geometry/default/RTL/selected footer/compact/window/chrome-gap/limited-space/invalid input, then managed signed BFT and unchanged original Flow1 across3styles, Fit and canonical editor/cancel. Phone/HE/gesture/resize gates remain separate. No native success yet; frozen ffd/c26 failure and all previous evidence retained.

## Original MiniMap touch and real window acceptance — c301f032, 2026-12-08

Non-trivial additive native acceptance, authorized by the owner's continuous completion request for original controls, real task identities, RTL/LTR and window resizing. Root owns this isolated test branch; the native owner continues unchanged13f acceptance independently. This records the existing approved scope before implementation; no new user approval is needed for the already requested checks.

Goal: prove native touch on the original SwiftFlow MiniMap pans the displayed graph under each original Hanlin launcher, retains task identity and zoom, and leaves the canonical editor usable. The existing Flow containment and background pinch/pan tests remain unchanged and separate. A later actual-window check must measure real window bounds and UI state; helper math, orientation alone and requested dimensions do not constitute window-resize acceptance.

Inputs: the original demo seed, exact source SHA, owned simulator UUID, explicit en/he language and phone/tablet family, a new evidence directory, and the pinned SwiftFlow b8d018fbe8a7e154bbdc4aaab0dbacfae97ec280 implementation. Outputs: raw native screenshots/hierarchies, measured task/control frames, original task IDs/titles/status values, the actual drag coordinates and an append-only result receipt.

Constraints: tests only; no changes to App, GSDKit, SDK, TaskVisualizationKit, SwiftFlow, existing tests or dependencies. Use genuine XCTest touch coordinates on the measured original control. Never call its viewport API, add a replacement control, fabricate task IDs or weaken an existing assertion/deadline. The original MiniMap has pannable=true. Its rendered12pt outer padding and20pt internal padding locate the fitted viewport center; those source-bound dimensions choose a real touch location only. Pass/fail is based on independently observed rigid task movement and canonical editor identity, not a duplicate MiniMap model.

Edge cases: original floating/toolbar/quick-composer styles; English/Hebrew; physical left-to-right graph coordinates under RTL; culled offscreen nodes; selection footer; controls or launcher covering a touch; invalid fixture ownership; a no-op drag, zoom or single-card move; a wrong editor opened after transformation. Retain at least three actually hittable common task witnesses. Compare only observed identities; do not claim unseen task-state or disk persistence.

Acceptance:
- Original measured MiniMap and Controls remain contained and do not overlap the launcher before and after touch.
- One physical horizontal MiniMap drag moves at least three common real task buttons by the same nonzero opposite horizontal vector, preserving their rendered size, pair distance, title and status.
- A transformed real task opens its canonical editor with the observed title; Cancel restores the same canvas.
- Every launcher produces raw before/after touch and editor evidence. Actual family/language/source/UDID are recorded.
- Compile and run the additive native test on the unchanged product before considering a product change. Any genuine failure is retained and diagnosed at the original component. No PASS is inferred from syntax checking or source inspection.
- Actual window resize remains a separate pending gate until a runnable native scenario and observed real bounds are established. Existing Catalyst demo hooks use UIWindowScene.sizeRestrictions, but their presence is not a completed acceptance result.

Out of scope: replacement engines or UI, account login/production data, new product features, changing original21/9 tests, cloud deployment, build-number allocation or release.


## Measured Catalyst window and retained editor draft - c301f032

This implements the separate actual-window acceptance already authorized above. Use the existing Mac Catalyst --demo-window hook and its original Darwin notifications; they change UIWindowScene.sizeRestrictions. The original --demo-seed harness uses an in-memory database, signed-out token store, isolated defaults and per-process scratch seams (GSDApp and HarnessLaunch). Do not use a live user store or change product hooks.

For each original launcher, navigate to original Workspace/Flow at a measured wide window, then use the original New Task command to type a title and multiline description in the canonical root editor. Cross to an actually measured compact window and back with the dirty draft retained. Verify exact typed values and reachable original Save/Cancel. Explicitly discard through the original confirmation. Cross both window widths again with Flow selected, without renavigating; original Fit/controls/MiniMap/launcher remain contained and clear and at least three task identities remain. Returning wide must restore the initial measured canvas dimensions. A requested size or a retained screenshot alone is insufficient: native window widths must actually differ by more than400pt and cross compact/regular ranges while height remains unchanged.

The class is compiled only for Mac Catalyst and has no synthetic iOS skip/pass. Record exact source, language and unique run ID, real window/control/task geometry and screenshots inside the runner's own temporary directory, plus XCTest attachments. This qualifies Catalyst window transitions only; it does not prove iPad window gestures, disk persistence, personal accounts or new product behavior. Original RefreshBaseline width/editor/selection tests remain unchanged. New native and Apple build results remain pending until actually run. Use separate managed Catalyst build/runtime evidence from the iOS MiniMap runner.


## Dashboard full viewport and scroll end — c301f032, 2026-12-08

Root authorized this bounded successor after inspecting actual 1efca iPad EN01 evidence. The earlier dynamic outer padding kept the original quadrant values clear but reduced the whole ScrollView viewport. The floating launcher must not reserve a permanent full-width bottom band. This is a standard local UI correction with one additive native regression, not a new product API.

Inputs: the existing outer GeometryReader, original global Hanlin exclusion rectangle, physical pixelLength, original DemoFixtures and canonical task editor. Output: the same bounded measured clearance applied to native scroll content, with the original ScrollView frame and full Surface.paper background retained. Hidden/toolbar/nonintersecting footprint still gives zero. No fixed-height strip, extra launcher, state, gesture, automatic scrolling or replacement view is introduced.

The sole layout change is outer padding to contentMargins(.bottom, measuredClearance, for: .scrollContent), following existing Browse. Add passive identifiers to the original ScrollView, its existing outer viewport container (with native accessibility containment), and the existing upcoming-deadline Button for real native identity. No proxy, frame override or added view. Every original Dashboard section/action, host/Flow/Kit/SDK, dependency and original acceptance file remains byte-identical.

Acceptance: the existing original01 remains unchanged and must pass again on the exact successor in all four profiles. A separate native test must observe the ScrollView's real frame extending beneath floating/quick launchers, perform bounded real scroll gestures to the final seeded deadline, verify full native row containment/nonocclusion, open its original canonical editor and cancel, for floating/quick/toolbar styles. Native geometry assertions use exact containment/intersection and the original strict maxY comparison. All four native ScrollView edges must also equal the observed existing container edges within one actual physical pixel for AX rounding, so a smaller reserved band cannot pass. One physical pixel also bounds stable scroll-end detection; no original test tolerance is changed. Raw geometry, hierarchies and screenshots are retained before assertions.

End-only content clearance does not prove every arbitrary intermediate scroll position is clear of an overlay. Do not claim that guarantee; original01's existing legend assertion remains the independent gate. English/Hebrew, iPhone/iPad, Apple compilation and actual scroll/editor behavior are pending. The existing 1efca PASS is historical and is not successor acceptance. No core/Kit test replay without an affected input.


## Dashboard intermediate legend clearance — c301f032, 2026-12-08

Observed RED: exact f042 iPad EN original01 completed at unchanged line418 because the original floating capsule covers the Schedule legend value. Native2e04 and independent599622 preserve the failure and closed ownership. The original test's reveal loop stops at hittability; hittability did not establish nonintersection. The full viewport is now visible, so restore neither the old outer padding nor a fixed AI strip.

This is a non-trivial but bounded host-geometry correction. Root authorized the source investigation/draft and owns review before compilation/publication. Inputs are the existing original legend's bounds anchor, active Dashboard route, the original launcher size and host container, existing footer placement, layout direction and physical pixelLength. Output is the existing launcher's bottom padding and the original fixed host scroll-content clearance. No SDK, Kit, task/store, chart/legend content, original test, duplicate launcher, proxy, replacement engine, automatic scroll or viewport-size change.

Use an anchor preference on the actual populated Dashboard legend. Retained inactive compact tabs emit no anchor; regular Dashboard is mounted only for its route. Removed/empty content removes its anchor. Resolve anchors inside the existing root overlay's GeometryReader on each layout, converting its local rectangles to the same global coordinates as the existing host helper. Do not cache geometry or introduce an asynchronous frame reporter. The original footer helper remains byte-identical; a separate collision-only stage starts at its result, lifts monotonically above intersecting content, treats separate rectangles separately and caps at the original full-size launcher's available space. At most one fixed boundary per content rectangle can increase padding. If space is insufficient, preserve the actual overlap for acceptance to report.

Scroll-end clearance must not depend on vertical lift: consume the existing host-measured gsdHanlinListBottomClearance (original Browse policy), gated only by the active Dashboard and original visible, measured launcher presence. The host extent derives from measured launcher height and original base padding/gutter. No launcher-position or intersection test may switch that margin when content avoidance moves the capsule above a short Dashboard viewport. Keep full original ScrollView and Surface.paper; inactive, hidden, toolbar and unmeasured states provide zero. A visible launcher outside the Dashboard viewport retains the same content-end margin; this explicitly supersedes the first draft's off-window/intersection gate.

Preserve the nine existing footer cases byte-for-byte. Add focused cases for fractional content intersection, already-clear above/below/separate rectangles, translated RTL physical corners, composition with the existing footer, chained collisions independent of order, disjoint gaps, and limited/invalid geometry. Actual original01 remains unchanged and must qualify the successor; the separate viewport/end-row/editor regression remains required across floating/quick/toolbar. Record current-source iPhone/iPad EN/HE results, and explicitly assess other host consumers before claiming evidence reuse. Existing core/Kit passes are not rerun without changed inputs. No native or Apple PASS is claimed by this draft.

### Dashboard avoidance margin correction (source review)

The original visible-launcher presence and fixed host scroll extent determine Dashboard end clearance. The lifted launcher position must not gate that clearance: in a short root, moving above the Dashboard viewport must leave the same scroll-content margin. Nil/hidden/toolbar/unmeasured launchers contribute zero. Keep the original full viewport and original UI assertions.

## Presentation-owned task draft — 14 December 2026

Non-trivial app-only correctness change, authorized by PRODUCT-DEVELOPMENT-CONTINUOUS-V5.
The existing exact Calendar RED establishes loss of installed TaskEditor state during B typing.
The current owner authorizes independent product development and safe product PRs/merges.

Goal: keep one complete editing draft for each admitted presentation even when SwiftUI
reconstructs the editor content. The underlying framework trigger remains unproven.

Inputs/outputs: the existing new-task/prefill or edit request seeds one presentation object.
The original task ID, opened-as baseline and all editable fields retain their meaning.
Views bind directly to that presentation. Save still enters TaskEditorSave/TaskStore
with the existing admission predicate.

Constraints: no second Store, persistence write before Save, shared draft across presentations,
account/queue/renderer bypass, test action or deadline change. Preserve Cancel/discard,
rich-input commit, save reentrancy, reminder normalization, merge, Undo and SDK/Kit pins.
Immutable 438/b3/18cd/8edf sources and RED evidence remain unchanged.

Edge cases: sequential creates have independent IDs and fields; reconstructed content in
one presentation preserves typed and unsubmitted fields, baseline and save state. Edit
keeps the original task and concurrent Store merge. Revoked account/root cannot save.
Cancel releases that presentation; a later create starts empty.

Acceptance: source peer review, original simulator BFT, exact source/Products binding,
then the original Calendar phone EN selector, 1800-second controller, six SQL checkpoints
and nine checks. The original Rich and iPad cases remain independent gates. Existing
account-admission and EditorDraft controls remain applicable. No synthetic replacement.

Out of scope: Kit, SDK, backend/cloud, schema, release/signing, test rewrites, restyling.
