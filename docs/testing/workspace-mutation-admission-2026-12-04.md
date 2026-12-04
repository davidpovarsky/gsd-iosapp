# Workspace mutation admission — 2026-12-04

## Problem and boundary

A workspace callback can await the original TaskStore.fetchTask lookup while its
account or root selection changes. The lookup itself is a plain repository read.
Checking admission only before that await allowed the resumed callback to enter
a Store mutation after its UI origin had been revoked.

The fix keeps the original Store, repository, SDK error semantics and task IDs.
GSDTaskWorkspacePresentationSession now exposes a captured action predicate using
its existing generation and scope. GSDTaskWorkspaceView captures it while rendering,
combines it with the optional Hanlin predicate, and passes the same predicate through
dispatch. It never obtains a new lease inside an old callback.

GSDTaskWorkspaceMutations checks before reading, after the read, and in every public
mutation after awaiting the helper and immediately before calling the original Store.
Its initializer's default preserves independent callers. The existing presentation
generation also keys only the inner Kit subtree, so old search, error and busy state
cannot carry into another account/root generation. The outer host retains its original
connection and disconnect lifetime; scoped presentation preferences stay shared.

This boundary does not roll back a mutation that already entered the Store. Desired
completion atomicity, observer retry/status and the original editor's retained Save
task are separate owner contracts. No Store, SessionStore, model, SDK, editor, pins or
project generation inputs are changed here.

## Focused native fixture

Acceptance/GSDWorkspaceMutationAdmissionTests.swift compiles the original app
SessionStore, KeychainTokenStore and presentation helper with their original library
dependencies. The compile-only SyncCoordinator fixture traps any call and the real
SessionStore receives coordinator:nil. Synthetic in-memory tokens exercise original
signOut/enteredForeground identity updates. All network requests are rejected.

The database is the real AppDatabase with original GRDB task and sync repositories.
An SQLite statement trace suspends the first actual task lookup on its database
worker. The main actor revokes A and returns to A, then releases that read. No
replacement repository, task engine or mutation implementation is used.

Four methods cover:

- Delayed reads for completion, move, due date, dependency add and dependency remove:
  the old callback must return staleContext with zero SQL writes, unchanged rows and
  unchanged outbox, while a newly captured callback becomes available again.
- Admission already revoked before entry: zero repository reads and zero writes.
- Canonical root equality, root A/B/A, disconnect and reconnect callback lifetime.
- Current and default-compatible callers: all five actions persist through the original
  Store and enqueue the actual persisted payload, preserving unrelated fields.

For baseline only, GSDWorkspaceMutationAdmissionBaselineFixture.swift defines an
explicit compile flag that adds the new initializer/property with the old behavior:
ignore the supplied predicate and admit the callback. Production sources remain
unchanged at 3b5d77ddf0e5d3ecb160cc624c64b055ccf52445. The same tests therefore fail
on behavior, not on an absent API. The flag is removed for the fixed source.

Baseline source 444665a0937b649c7d62f1511ccb3e906bcc4aba executed all four native
methods: 52 expected assertion failures, zero unexpected failures; the valid/default
write case passed. The raw log SHA256 is
99a7e8f02e8f613b8c1d50654e98d11cc0a5de8fc42031134fc3bbcf2f33f0d8.
The real delayed writes and outbox changes are retained in private evidence.

Fixed-source native results and the required incremental generic iOS consumer build
are recorded in the source-bound private handoff. No original native21, device UI
acceptance, full suite, soak, signing or release check is represented by this fixture.
