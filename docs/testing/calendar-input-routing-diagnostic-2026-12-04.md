# Calendar input-routing diagnostic

This separately named XCTest collects input-routing evidence over the frozen application at `a03c91e6600d9b04a9185f1a843984e9583a742a`. Its original strict completion diagnostic remains unchanged, including its actual failed hittability assertion.

The runner operates on a newly owned clone of that diagnostic's shutdown simulator. The original simulator, its task database and its evidence remain protected. The cloned task keeps the same canonical ID and data; this diagnostic does not seed or create a task. It opens the original Workspace and uses the original First scheduled task navigation, which remains correct across a date rollover.

## Evidence and actions

Before any probe, the test records unique native queries, existence, enabled state, hittability, frames, containment, PNG and accessibility output for the completion control, its sibling title, and the Due and Close controls outside the Card. An external nonce-bound observer captures the real SQLite state and runs a bounded debugger inspection of the owned App only. Public UIKit window hit testing returns only scoped UI class, frame and interaction information. A hosting view result may be inconclusive about internal SwiftUI routing.

The test requires debugger detachment, App resumption and a fresh unchanged canonical state before considering a probe. Only an explicitly authorized opaque-routing result permits one physical center tap on the currently unique, enabled and visibly contained completion control. The exact computed coordinate and native hittability are recorded. No title, Due or Close action is taken during this probe.

The original read-only SQLite reader validates the canonical task and outbox after the diagnostic. Its result must either remain entirely unchanged or contain only the expected original completion update. The observer retains raw reads before semantic validation.

## Limits

A successful physical probe is classification evidence. It never establishes the unchanged strict `Button.isHittable` test or full Calendar acceptance. Both acceptance flags remain false in every result. No Store, model, SDK, production view, dependency or application entitlement is changed.

At this source checkpoint, the new diagnostic and its controller have not run. Exact runner/App product binding, source/controller review and a fresh owned resource/device plan precede execution.
