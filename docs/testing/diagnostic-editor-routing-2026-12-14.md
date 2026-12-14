# Diagnostic editor-routing source — 2026-12-14

This branch is an observation of the original RICH05 iPad English failure
after a successful live task save. It is not a product fix or an acceptance
substitute. Base c66c39e29fdd3c6973c2b37e0d5129cf51ad2cc9 has the same source
tree as original native input 438231b278a950e167aa026f7a5577fe8cf98993.

The original eight native selectors already completed 6/8. Their Products,
results, controller and original source remain separately pinned. This
diagnostic source does not change the SDK, store, editor admission, selector,
assertion, input event, renderer deadline or native controller allowance.

EditorRoutingDiagnostic is gated by DEBUG, HarnessLaunch.isIsolated and the
existing --demo-rich-input-observation argument. It records at most 96
route/presentation-lifetime events, with no titles, document contents,
credentials, account identifiers, URLs or task payloads. Identifiers, booleans,
queue counts and event timestamps are written to a process-local temporary
trace, capped at 192 KiB. File I/O is serial and asynchronous. A diagnostic
collector copies the trace before deleting its own disposable simulator.

The observation records shortcut invocation, scene queue enqueue/consume,
editor-binding transitions, actual editor lifetime, renderer preparation,
canonical save return and requested dismissal. All calls return without
recording for ordinary launches. The diagnostic branch is not proposed for
product merge; only a separately justified product correction will enter the
approved product branch.
