# Local Hanlin admission and receipts — 2026-12-04

## Host boundary

The original Hanlin dispatcher revokes delivery and calls host.cancel for unresolved
invocations. This is distinct from cancelling the Swift Task that is executing the
host call. GRDB and TaskStore already support Swift Task cancellation; an explicit
host/context revocation must also be rechecked after a suspended lookup.

The local GSDHanlinHost.execute entry captures its context-reset epoch, original
context and invocation ID before validation or approval can suspend. setContext
rotates that private epoch even when a later context has the same fields as an
earlier one. After validation and consent, each of the 15 native mutation cases
checks the captured local admission immediately before entering its original Store
method. Completion checks admission before its already-completed no-op too.

The guard throws a private error only before this host enters a Store mutator.
That proven refusal returns notDispatched. Errors from original Store operations
or their final reads retain the original uncertainty handling. No postcommit
admission check is allowed to relabel a real committed mutation as a rollback.

Both success and failure insertion into the local results cache require the captured
epoch still to be current. A late old invocation can return an honest result in its
original context for SDK reconciliation without refilling a cache cleared by a reset.
A cached replay requires the invocation and receipt to match the active context.
Ordinary same-context Host.execute replay remains idempotent even after host.cancel
so a true committed receipt is not relabelled as a predispatch refusal.

The private perform parameter is optional and absent at invokeRemoteTool. Its guard
returns immediately for that absent local admission. The remote entry body is
byte-identical to the baseline; its context, cancellation and receipt behavior is
unchanged. No Store, SessionStore, Editor, SDK, model, pin or project changes are
part of this patch.

## Focused original-source fixture

GSDHanlinLocalAdmissionTests uses the original Host, Dispatcher, SDK invocation types,
TaskStore, AppDatabase, GRDBTaskRepository and GRDBSyncQueueRepository. Each fixture
owns a temporary file-backed DatabasePool. No custom task repository or mutation
implementation replaces the product code.

An actual SQLite statement trace signals a continuation rendezvous and holds the
selected task read on its own database worker. Ordering uses these explicit events,
not sleeps. A failure deadline bounds a missing checkpoint; a bounded semaphore
prevents an accidentally stranded database worker.

The four new methods cover:

1. Dispatcher invalidation after consent while the original lookup is held. The
   operation Swift Task is explicitly asserted to remain uncancelled. The dispatcher
   must retain the correlated notDispatched receipt while suppressing delivery;
   persisted rows and outbox must remain unchanged with zero SQL writes.
2. Exact A/B/A context reset during lookup. The old continuation is refused, a new
   current invocation persists, and a direct same-invocation Host.execute replay
   neither asks for consent nor writes again. A wrong-context request reusing that
   ID is refused; cancelling the original ID afterward preserves its truthful
   same-context committed replay.
3. Late successful and failed reads cannot refill a reset host cache. After the old
   A probe is refused under B, a valid B invocation reuses the fixture ID and must
   perform its own original read. This distinguishes cache insertion fencing from
   merely moving an initial context check before cache lookup.
4. Reset after a real update/saveEdits commit but during its final read. Only this
   original saveEdits onMutation boundary is used: it runs after the atomic row/outbox
   transaction. A second original pool connection verifies the persisted row and
   queued payload before reset and release. The SDK retains a confirmedCommitted
   receipt in the original context, with one persisted update; the old receipt must
   not occupy the new context cache.

The existing testApprovedCreatePersistsOnce remains the narrow SDK dispatcher
replay regression gate. It does not replace the direct Host replay assertion,
because the SDK's own cache can serve its replay without re-entering Host.execute.

## Evidence and limits

The immutable baseline contains only the new fixture above production source
215891251ba50d4a49a08b9c241f8ce937de35a1; no compatibility shim or missing new
API is involved. Native RED/GREEN outcomes, source manifests, exact commands,
capacity observations and the required incremental generic iOS consumer compile
are retained in the private source-bound handoff.

These checks do not represent original native21, device UI acceptance, a full
suite, a soak, signing or release acceptance. After entry into an original Store
mutator, its existing commit and reconciliation contract remains authoritative.
