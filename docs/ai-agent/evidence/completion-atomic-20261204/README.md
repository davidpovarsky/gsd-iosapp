# Atomic completion and recurrence — scoped delivery

## Outcome and verification boundary

The completion path now updates the current persisted parent and inserts its optional recurrence successor in one original GRDB transaction. A stale caller cannot overwrite a later parent edit or recreate a missing parent. A fatal successor row or bound outbox failure rolls back the parent and both outboxes. The original per-row unbound enqueue best-effort policy is retained explicitly.

Verification is **53 previously passing cases plus one targeted passing case** on identical production bytes. The first candidate gate remains **53/54 FAIL** because its retry oracle compared JSON object-key order. It is not relabeled as a single 54-case passing run.

This delivery does not close native UI, device, endurance, general load, external adapter, deployment, or TestFlight gates.

Base: `26c7b17da623aedb0bec356f8357c45991b99216`
Branch: `fix/gsd-completion-atomic-20261204`
Conversation: `conv-ffe07ff435bd42b8822960d4fe2aed3c`
Agent: `agent-e1f176b10cc642a8a92c90a69a5cdda8`
Run: `chat-08791f8b64f94ed8846bca1688908f56`

## Original failure and implemented behavior

The original Store fetched a parent outside its mutation queue, fell back to the caller when missing, persisted the parent and emitted its effects, and only then independently created a successor. The clean original RED run reproduced overwritten current edits, Saved-transition races, deleted-parent resurrection, two successors from overlapping toggles, and partial parent success when a successor failed.

The new `mutateTaskAndInsertSuccessor` requirement deliberately separates this multi-row command from the existing single-row seam. Its GRDB implementation:

1. Requires the original queue to share the same writer, or the explicit Noop queue. Unsupported repositories/queues and mismatched writers fail clearly.
2. Enters the existing bounded whole-transaction retry helper, with the original IMMEDIATE writer and immediate-error busy policy.
3. Reads the current parent. A missing row returns without clock, ID allocation, writes or effects.
4. Applies the existing toggle and Saved refusal to that row. Two successful concurrent toggles complete and reopen; they are not two idempotent completion requests.
5. Resolves each row's existing queue generation independently, including retained failed and delete entries.
6. Updates the existing parent, inserts the successor, and records their original queue payloads in the same transaction.
7. Reads both rows back inside the same transaction. Missing or undecodable readback fails closed.
8. Emits callbacks and reminders only after commit, in original relative parent-first order.

An active successor-ID collision or a successor ID equal to the parent rolls everything back. The original RecurrenceEngine remains unchanged and supplies recurrence dates, lineage, cloning, checklist resets and rich content. No model, schema, SyncQueueRepository, ordinary save, rank/focus, UI, host, Watch, intent or notification handler changed.

## Retained policies and observable ordering

Queue binding is still per task ID. A normally new successor is unbound; it does not inherit its parent's generation. A bound queue failure is fatal. An unbound statement-level enqueue failure remains best effort, so that task may commit without its queue row and receives no enqueue callback. The actual unbound RAISE(ROLLBACK) control is distinct: GRDB detects the aborted transaction and prevents subsequent autocommit writes; the whole operation fails without effects.

One action-local lazy cache retains the successor ID and original generated checklist IDs across retries. The injected successor factory still evaluates once when a successful attempt completes a task, even if the original recurrence engine returns no successor. Reopen, initial Saved refusal and missing-row paths do not allocate it. Failed attempts may now allocate an unused ID before a parent failure; this timing change is documented in the reviewed design.

The successful-path clock contract remains two readings for nonrecurring completion/reopen and three for recurring completion: one domain timestamp and one independent original queue timestamp per queued row. Saved refusal still consumes its original domain clock reading before refusal. Each retry reads current state and time again.

Callback/reminder order after commit is parent callback if enqueued, parent cancel or schedule, successor callback if enqueued, successor schedule. The Store FIFO is released before asynchronous reminders. Cancellation after a commit does not suppress effects for an already committed mutation.

## Native evidence, kept as separate phases

| Phase | Production | Coverage | Actual result |
| --- | --- | --- | --- |
| RED1 | Unmodified base | 21 functions / 40 cases | Failed; includes one invalid focus-rank fixture in addition to product failures |
| RED2 | Unmodified base | Same 21 functions / 40 cases, valid rank fixture | 27 failed / 13 passed; 99 issues |
| First candidate | Store 3319697b / Repository 5086c092 | 34 functions / 54 cases | 53 passed / 1 failed; sole failure was raw JSON key-order oracle |
| Targeted correction | Same production bytes; only retry oracle changed | One case | Passed; two injected attempts, one ID-factory call, once-only persisted rows/outboxes/effects |

RED1's rank 7 fixture was normalized by the original TopThree decoder. Only that fixture value changed to a valid rank 2 before clean RED2; both sources and logs are retained.

The first candidate's two raw SQL observations contain identical successor IDs and identical ordered Subtask values. JSON encoding does not promise object-key order. Root and an independent peer confirmed the raw difference. The corrected assertion uses the original GSDJSON decoder and compares all ordered Subtask fields plus successor IDs. Attempt count, factory count, row/outbox count, callback sequence, scheduling, invocation count and product bytes remain unchanged. Original RED2 already failed the unchanged attempt-count and persisted-state assertions. Only the corrected case was rerun.

Raw log SHA-256 values:

- RED1: `a4de02f018958ebeddd34687abd6379d14ad23dfad077c921f0fce6e1528b421`
- RED2: `66b4a9b0efe260ee5c046678b82a337cea3751fe31cda2900bfcf5088e4a0f2c`
- First candidate: `8c391cc36ce3044ea1ce90a74c202ca1c3e40131c26a95c42883a051620d09e9`
- Targeted case: `b5ce106edf39595308411c0eac54cf7e95f8dcfed053731d89f40440cec09ab8`

The three new focused files contain 21 functions / 40 cases. Real repositories and original queue tables cover one Store, two Stores sharing a writer, and two separate pools over one database. No test client retries are present. The transient SQLite BUSY case is a deliberately injected SQLite-function error, not a held-lock or load benchmark. It exercises the unchanged production retry helper.

The other 13 original functions / 14 cases cover recurrence, nonrecurrence, reopen, stale completed callers, timestamp updates, reminder hooks, queue operations and notification/background database behavior. Only necessary fixtures now use the supported original GRDB queue and existing mutation observation; their assertions remain intact.

## Source and provenance

Final production SHA-256:

- TaskStore.swift: `3319697b8e022574b5c3b5e3a8b71fc00e21a0fc96548d1f2ae499239615f7a7`
- TaskRepository.swift: `5086c092e15008c67b3fbbe0d06113cba207c97d44d552231923402235e74f56`

Unchanged RecurrenceEngine: `c4423847346f81c97c6f8379bf43d7e7ee726aa9c47c389c371d4b49f34bd8bd`.

Each dispatch binds 143 source/package/test files. Original test sources, original and candidate receipts, gzip copies of raw logs, fixture corrections, oracle diagnosis and exact source bindings are retained in this directory. The original approved design is preserved unchanged as DESIGN.md. verification.json lists hashes and the scoped outcome.

Runs used the reserved Mac2 workspace, original Swift 6.4 package, pinned GRDB 7.12.0 revision 92a554cd0d5e8d67cb18993c6054e73fe42c066c, separate scratch/cache paths, two jobs and the original package's existing dependencies. No simulator or release job was started. Commands and timing are in each result receipt.

## Remaining integration and limits

See EXTERNAL_ADAPTER_HANDOFF.md for exact protocol signatures, five inventoried wrapper paths and the three observed completion probe paths. Active native-owner files were untouched. Existing probe barriers referring to an external second read may need a coordinated equivalent at the new transaction boundary; forwarding alone does not establish their acceptance.

The earlier Saved contention limitation remains open: its first candidate was 45/46 FAIL with explicit SQLITE_BUSY, then an unchanged isolated three-mode diagnostic passed and a test-traced 46-case gate passed. The earlier untraced cause is unknown, tracing changes scheduling, and the unchanged bounded retry may still exhaust with an explicit error. This completion result does not supersede that evidence or justify a timeout increase.

Cross-store asynchronous reminder ordering remains open. Outer Watch, intent, notification and bulk prechecks do not become atomic idempotent completion commands. General save/saveEdits, Saved notes, focus/rank, archive/restore and unused subtask reordering are outside this delivery. Production deployment and device acceptance remain separate.
