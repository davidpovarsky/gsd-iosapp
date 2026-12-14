# Root editor account admission — 2026-12-14

## Product change

The Matrix/Browse/command-palette root editor previously used TaskEditorView's
permissive default predicate. Workspace editors already retained an opening
account/root predicate after PR7, but the root sheet did not bind the original
SessionStore account. A retained draft could therefore enter the original Store
after that account had changed while renderer preparation was suspended.

TaskEditorAccountAdmission now captures the validated original SessionStore
account. Observation revokes that opening admission synchronously when its
canonical identity changes. Returning from account A through an unresolved
state back to A cannot revive a previously opened draft. Current signed-in and
guest editors remain usable. No credential, task schema, database implementation
or synchronization engine changes.

AccountBoundTaskEditorView retains that admission through SwiftUI updates and
passes it to the existing TaskEditorSave boundary. The root reports the actual
editor dismissal through ContentView.finishEditorPresentation. A nested rich
editor or dependency sheet disappearing does not revoke the root draft.
Replacing the SessionStore object also invalidates the old presentation.
The existing renderer commit, pending-field handling, original create/edit merge,
error presentation and dismiss behavior remain the Store path.

TaskVisualizationKit is also adopted from merged PR2 at
5d2a8eb8d5fafb0797036e8dee0f9b2fcb71b381. XcodeGen generated the project file;
Xcode's resolver generated the lock. Only the Kit revision changes among the
17 product pins. Hanlin remains 53492f1a3bdc837e8d507968326e5e803566cf4b.
The focused package similarly retains its other four pins.

## Focused verification

The original seven GSDWorkspaceMutationAdmissionTests remain. Three tests cover
the new root scope using the actual SessionStore, TaskStore, GRDB task/sync
repositories, SQLite transaction tracing and outbox:

- Revoke the account during suspended preparation, for both create and edit,
  including A -> unresolved -> A. Require staleContext, zero SQL writes and
  identical persisted rows and outbox.
- Revoke before preparation through an account change or explicit presentation
  invalidation. Require no preparation or repository reads/writes.
- Save with a current signed-in account and with a guest, for both create and
  edit. Require the original merge to preserve concurrent completion and the
  outbox to contain the actual persisted payload.

The existing compile-only SyncCoordinator fixture still traps if called.
SessionStore receives coordinator:nil. The network fixture rejects all requests;
there is no personal account or network test.

| Run | Actual outcome |
| --- | --- |
| Old root wiring control | 10 methods; 2 failed with 14 assertion failures, 0 unexpected; 8 passed |
| Bound root candidate | 10/10 methods passed, 0 failures, 0 skips |

The control compiles the candidate test package with
GSD_ROOT_EDITOR_UNBOUND_CONTROL, selecting the old root caller's actual
TaskEditorSave(store:) default. It retains the same real Store and test inputs.
It is a controlled reproduction of the missing root wiring, not a baseline app
build or a UI acceptance result. The successful run omits that definition.
Source maps record all 45 focused input files; the original SDK contract files
match the earlier verified SDK source hashes.

Host: the replacement Mac1 M4, 32 GiB, Xcode 27.0, Apple Swift 6.4.
Owned workspace: /Users/m1/builds/gsd-root-editor-naama-v5-c82b4f9b.
The control finished naturally after 121.23 seconds; candidate after 25.46.
The recorded child max RSS values are 775421952 and 490766336 bytes respectively;
these are resource.getrusage child maxima, not simultaneous process-group sums.

## Build restoration and outstanding acceptance

The original SDK installer and portable asset helper both completed with the
existing Python 3.12 interpreter. XcodeGen completed. The first full iOS
Simulator build stopped before compilation because the new Mac lacked the
existing EquatableMacros trust record. The original record on Mac2 exactly
matched package equatable, target EquatableMacros and revision
597c2bb34af0c51331eb3b5e705f942d8ee20daa. Authorized restoration copied that
existing record byte-for-byte; source/destination SHA-256 both equal
7d1821befdef1327439a77047600813d40a3da350f4d1ab7cd6be01f1eebc39c.
No new trust decision or skipMacroValidation flag was used. The original failed
invocation and restoration receipt are retained.

The full original consumer builds subsequently completed on the same source:

| Build | Exit | Elapsed seconds | Scope |
| --- | --- | --- | --- |
| GSD iOS Simulator app | 0 | 445.303563 | 107-target graph; CODE_SIGNING_ALLOWED=NO |
| GSDScreenshots build-for-testing | 0 | 26.938574 | Simulator ad-hoc signature only |
| GSD Mac Catalyst app | 0 | 421.787812 | CODE_SIGNING_ALLOWED=NO; build only |

All used the original mac-storage build wrapper and three compiler jobs. The
Catalyst result is a build result; no Catalyst UI or physical-device result is
implied. No release signing, upload or TestFlight action was performed.

## Original Rich native acceptance

The original run-native.py controller (SHA-256
1e42de7e51dd5a36cef1cd85232e3aeebe0116e9f3ced41bfe53d0b4130a824d)
ran both unchanged RichTaskContentTests selectors in all four profiles on iOS
27.0 (24A434), sequentially with one worker and each selector's original
600-second controller allowance. Each profile used its own newly created
simulator and isolated demo storage. No personal account or live user store
was used. No test was skipped and no controller allowance expired.

| Profile | Mixed content save/reopen | Canonical completion action |
| --- | --- | --- |
| iPad English | FAIL, RichTaskContentTests.swift:32 | PASS |
| iPad Hebrew | PASS | PASS |
| iPhone English | PASS | PASS |
| iPhone Hebrew | FAIL, RichTaskContentTests.swift:272 | PASS |

This is 6/8 actual passing selectors; RICH05 remains open. In the iPad English
failure, the failure-time accessibility hierarchy already contains the live
Matrix card for the newly created task, with its rich fallback text. A separate
empty New Task editor remains presented, with an empty title and disabled Save.
The input log contains one initial Command-N. These facts identify an additional
editor presentation after Save, but do not yet establish whether routing or
presentation lifetime caused it. The failure occurs before the original reopen
assertions, so that profile's content roundtrip remains unaccepted.

The iPhone Hebrew failure occurs after selecting the table template, when the
original first-column field fails to exist. Its failure-time hierarchy has
returned to the rich editor without the insertion form. No selector, assertion,
timeout, original SDK or interpreter was changed to obtain these outcomes.

The original controller shut down and deleted all four disposable devices with
exit 0 and no timeout. Its PID 50766 was absent at 17:45:43 UTC. BFT PIDs
46768/46772 and Catalyst PID 52742 were also confirmed absent. Completed native
jobs hold no future RAM/NEW allocation. Raw xcresults remain under the pinned
Mac workspace's acceptance-rich directory, with a complete file hash manifest
included in the evidence. Calendar, physical-device and distribution acceptance
remain separate.

## Source and evidence

Base: eed21e74e10e02d107faa5947dabbbaf619e882b,
integration/gsd-history-sync-20261211-a6e3a837. Development branch:
fix/gsd-editor-account-naama-c82b4f9b.

Evidence under evidence/root-editor-account-20261214 includes the unchanged
native test logs/results, input hashes, exact package manifest and lock, runner,
SDK installation result, XcodeGen result and original macro restoration receipt.
The earlier mac-storage invocation incorrectly supplied SwiftPM arguments to
its Xcode-only wrapper and exited 64 before any test; that infrastructure
attempt is preserved as swift-wrapper-invocation. SwiftPM ran directly after
the already successful disk/capacity preflight, with an owned scratch directory.

Candidate log SHA-256:
28f6a7b73b84941c2206ab5211516d8c5b01f4355c99417c3877ffe55366d3fe.
Control log SHA-256:
82aa4f21f473188d5118c60d007c91f1c2046f32639f65e1cc6e719da6fd3c0d.

## Integration and source binding

PR8 merged to the approved product branch at
c66c39e29fdd3c6973c2b37e0d5129cf51ad2cc9. Its source tree
d75d5aea89c3744632166a7875bf270fd6ea2209 is identical to the actual build input
438231b278a950e167aa026f7a5577fe8cf98993. The native receipts intentionally retain
438231b as their input SHA. The source-binding check matched 1,820 tracked entries,
including the three original development-tool symlinks; no native source
difference was found. Documentation-only additions were outside the compiled
input binding.

The BFT Products were frozen in a separate APFS clone before test execution.
The 932-entry products manifest has SHA-256
c088189b8a473beffe69a295e1e3e61680cc2037a40e92c21eaed6e958840def.
The native subdirectory records the controller, launch binding, original
profile receipts and logs, Catalyst log/result, failure-time accessibility
hierarchies and xcresult file hashes. All 61 transferred proof files were
independently checked against the source manifest on GCP. The complete transfer
archive has SHA-256
460ac107a7f1adc8420ad9be38820b5f9b0412a4b4b471f521d305362af8f8e8.

The original iOS and BFT build logs are preserved as gzip files alongside their
raw/gzip hashes and result JSON. The partial first attachment-export attempt
timed out after its diagnostic 30-second limit; it was not a test rerun. The
retained failure hierarchy and activity data came from the existing xcresult.
