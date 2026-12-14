# Workspace editor lifecycle diagnostic — 2026-12-14

This is a diagnostic source branch, not a product fix or native acceptance.
It extends diagnostic source `0a9719c0bb5db8ce57b88dc2f908f1e2c2084068` without changing
product routing, state assignment, admission, selectors, test assertions, SDK, or time budgets.

## Original failure driving this diagnostic

The unchanged full Calendar phone EN case on product source
`438231b278a950e167aa026f7a5577fe8cf98993` failed after 100.799 seconds
(xcodebuild exit 65) before the Calendar phase. Task A was created through the
ordinary guest UI and its due date was saved. Creation of B failed because
`editor-save` was disabled and the actual title field was empty. The original
result remains a failure; the six SQL checkpoints were not reached.

Original run: `/Users/m1/builds/gsd-calendar-naama-v5-c82b4f9b/acceptance-calendar-phone-en`.
Result SHA-256: `c4eaabf88e8b157ac2eb71bd5d6bd23c07a4dafd6b261208c2d7ffd6faa16090`.
Failure screenshot SHA-256: `a7cf1701d396ba57db90ee1152830767d6ca60f151876367402770564d308924`.
Failure accessibility SHA-256: `2bb89cec06ee22825baea858be4bd7707091b8b9c700a2edb1ce757ecc87144a`.
App stdout SHA-256: `b7639bae4a8170b5284119a263ff114c9fdc7bff9f4f5f35d49a3f1c878f0f54`
(11,949,869 bytes; exported from the original xcresult).

The native log shows the title AX node `4576031232.472` was keyboard focused
at 19:07:37.975 UTC. Type synthesis ran 19:07:38.024–19:07:38.727. The Save
AX node changed from `4785301344.440` before typing to `4589023104.522` after
typing; the failure snapshot has an empty title and no keyboard. These facts
do not establish why the view changed. Guest validation is explicitly supported,
and the same run already saved task A. No guest policy change is justified.

## Added observation

The existing DEBUG + isolated harness + `--demo-rich-input-observation` gate and
96-event / 192-KiB file bounds remain unchanged. The additional events record
only title presence (boolean), focus, compact/accessibility branch, sheet detent,
workspace presentation generation, and editor request/lifetime. They do not
record typed text, account values, task contents, external endpoints, or secrets.

The previous iPad EN root routing diagnostic passed once and did not reproduce
the original blank composer. This successor observes the distinct Workspace
caller that the Calendar test actually uses. Neither diagnostic is a substitute
for the failed original tests. No additional native test was launched by this
source preparation; native execution requires current peer/resource fit and
source/product binding in its own isolated workspace.

## Ordinary Calendar launch boundary

The full Calendar test deliberately launches without `--demo-*`, which keeps its
ordinary file-backed guest database. The rich diagnostic launch flag would also
activate `HarnessLaunch` and change that contract. It must not be added.

The diagnostic writer therefore has a separate fail-closed DEBUG Simulator gate:
`GSD_WORKSPACE_EDITOR_DIAGNOSTIC=1`, the original fresh-simulator marker, and
a valid expected simulator UUID equal to the actual `SIMULATOR_UDID`. The
controller supplies those values only for its newly owned simulator. The rich
gate remains unchanged. No launch flag, test source, assertion, store selection,
admission policy, or deadline changes. Both gates remain disabled in ordinary
product launches; the additional gate cannot run on a physical device.

The first fa54 build remains attributed to fa54 (trace disabled for ordinary
Calendar). The gate change requires a separate successor source/build receipt
before the original selector is executed. No native result is claimed here.


## Direct sheet-context observation

The b3 original Calendar run reproduced the failure and recorded 29 bounded events.
Task B acquired a nonempty title, then its TaskEditor state disappeared and two
new empty editingTaskIDs appeared within about 0.3 seconds. The Workspace request
ID and presentation generation stayed stable; the observed admission calls were
true. This proves a state lifetime replacement, not the source of that replacement.

The next diagnostic adds a deduplicated observation at the exact sheet-content
conditional. It evaluates the existing host predicate once, uses that same value
for the existing conditional, and records changes in host admission, presenter
size class, target ID and generation. It does not remove the conditional, add a
new view identity, change presentation tokens, change a test or alter the store.
A locked diagnostic-only last-state table avoids logging on every body evaluation;
it is bounded by the existing 96-event limit. The existing 192 KiB file limit and
fresh-simulator activation gate remain unchanged. No UI @State is written while
building the sheet body. A true/false transient that an onAppear callback could
miss will be recorded at evaluation time; an unchanged context is recorded once.
