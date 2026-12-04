# Atomic editor saves against the current task

## Scope and result

The shipped task editor, Saved editor, weekly sweep, Hanlin host, rich-content action, and task workspace all call `TaskStore.saveEdits`. Its previous read → merge → general save sequence could acknowledge stale content, overwrite another editor's disjoint change, or recreate a task deleted or archived after the first read.

The candidate changes only that method and adds `nonisolated` to the existing pure `canonicalTags` declaration. A reverse-patch check proves the rest of TaskStore is byte-identical to parent `83a5768558d1883a43657bf350ea658c1c5c2c7c`. TaskRepository, EditorMerge, TaskValidator, the original normalizer body, general save, the shared private mutation helper, database schema, and retry policy remain unchanged.

The original macOS Swift package gate passed **20 functions / 33 cases**: 29 new cases and four existing editor/rich-content controls. This is scoped core-store evidence. It does not close the native UI, load, device, active-owner adapter, or TestFlight gates.

## Transaction and preserved behavior

After admission to the existing queued-mutation FIFO, the command captures the notification default once. The existing `mutateTaskAndEnqueue` transaction then reads the live row, applies the original EditorMerge against the editor's original snapshot, checks Saved/completed refusal, canonicalizes tags with the original helper, resolves a nil reminder default, reads the domain clock, and invokes the full existing validator. Only then does it resolve the original per-task queued generation and read the separate queue clock.

The normalized saved row and its outbox entry use the existing same-writer transaction. A missing task returns false without inserting a new row, generating an ID, reading a clock, or emitting effects. The editor's supplied ID does not redirect the original target. Unchanged editors retain the existing timestamp and queue behavior. Current completion, Saved state, timers, children, dependencies, and unedited rich-content bytes survive unrelated edits according to the original merge rules.

Callbacks and reminder scheduling happen after commit, using the repository's existing SQLite-normalized result. Cancellation before admission prevents writes; cancellation caused by the successful postcommit callback does not suppress reminder handling for an already committed change. The FIFO is released before asynchronous reminder publication.

Existing generation and queue policies are retained: bound enqueue failures roll back the write; original unbound statement-level enqueue failure remains best effort; supported NoopQueue remains supported; unsupported custom repository/queue implementations fail explicitly. This change does not promise delivery for an original unbound enqueue failure.

The extra declaration is documented in DESIGN_ADDENDUM.md. The frozen DESIGN.md is the pre-edit design independently reviewed by root and the peer reviewer.

## Original failure evidence and fixture corrections

| Phase | Product and test status | Observed result |
| --- | --- | --- |
| RED1 | Original product; first fixture | Swift 6 rejected mutable values transferred to parallel async-let calls. Compilation only; no runtime cases. |
| RED2 | Original product; immutable copies only | 16 functions / 29 cases: 19 atomic-contract failures, one fixture-only reminder failure, and nine passes; 76 reported issues. |
| Original reminder control | Original product; only unsupported 45-minute fixture replaced with original allowed 60 | That one control passed. The 28 other cases were not replayed. |
| GREEN1 | Candidate product; final tests unchanged from corrected original control | 20 functions / 33 cases passed, including four original editor and rich-content controls. |

The original allowed notification defaults are 15, 30, 60, 120, and 1440 minutes. The 45-minute control had been normalized to 15 by the original settings constructor; its assignment and matching expectation were corrected to 60. Both prior fixture versions and their original logs are preserved. No failed product assertion, concurrency rule, timeout, or retry bound was weakened.

The nineteen original atomic-contract failures comprised six stale-current-row cases, six delete/archive resurrection cases, three disjoint-editor races, early callback publication on an aborted row update, precommit cancellation loss, nonnormalized/precommit reminder observations, and the newly explicit unsupported-queue refusal.

## Meaningful coverage

The new actual-GRDB fixtures cover one Store, two Stores sharing a writer, and two separate database pools on one file. They use real queued rows, deletion tombstones, archive records, trigger failures, retained generations, original GSDJSON payloads, and postcommit observations. There is no mocked persistence or test-client retry.

The stale-read gate captures the old external fetch on the original source. The candidate has no such fetch: the same gate observes operation completion before a later independent mutation, proving that obsolete gap was removed. The separate three-mode disjoint-editor cases still start parallel callers and require both changes, two queue entries, and once-only callbacks. These observations are not represented as a broad load test.

Other controls cover validation before generation/queue-clock evaluation, conflicting and retained generation rows, bound row/queue rollback, unbound ABORT behavior, Noop and unsupported queue paths, exact rich bytes, current Saved/completed refusal ordering, original content/reminder grouping, unchanged-save clock counts, nil-default handling, and cancellation on both sides of commit.

## Evidence binding

Each native dispatch verified 148 source, package, lock, fixture, and affected-test file hashes. `native-source-binding.json` records final hashes, all four phases, their original raw-log hashes, and the limited changes between phases. The compressed logs reproduce the exact raw bytes when decompressed. `product-edit-proof.json` proves the two approved source changes only; `caller-constructor-proof.json` records shipped callers and the original same-writer app constructor.

The test command uses the original GSDKit package, the existing pinned GRDB checkout, unique Mac2 scratch/cache paths, two build jobs, and the existing deadline. No simulator, release build, production data, external owner's worktree, or unrelated native gate was touched.

## Limits retained explicitly

The prior Saved run's original **45/46 failure with SQLITE_BUSY** remains open, alongside its distinct isolated and traced receipts. The bounded four-attempt contention policy is unchanged and may return an explicit error. This editor gate supplies no general contention/load closure.

Cross-store asynchronous reminder publication can still be reordered. Notification settings are captured once at queued admission and are not atomically versioned with the database row. General save, archive commands, focus/rank changes, and native-owner adapters remain outside this change.

The source audit found the five existing external repository wrappers already documented by the completion handoff. It found no direct saveEdits calls in those wrapper files; their owner-specific runtime gates were not executed here. Production App/GSDApp constructs the original task and sync queue repositories on the same writer. Any custom wrapper that invokes saveEdits must forward the existing atomic method; silent fallback is not provided.
