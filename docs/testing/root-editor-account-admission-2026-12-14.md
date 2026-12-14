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

At this checkpoint, full app compilation is in progress. Native nested-sheet,
original rich-content, Calendar, Catalyst and physical acceptance are not
established by the focused package. In particular, the older RICH05 iPad Hebrew
blank New Task sheet is a distinct unresolved observation, not proved fixed by
this account admission change. Build/TestFlight release gates remain separate.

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
