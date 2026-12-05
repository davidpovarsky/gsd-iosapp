# GSD receipt admission and reminder boundary — 2026-12-05 UTC

Parent: e62d96d5c1dbb8cefde110c6d0b5d969e374a036. Owner: agent-ba82755d15094045b6ed9346a7f1cb52, conversation conv-a81ecac4a0fd467489df337f56ebd9e5.

## Product changes

The existing TaskStore receipt transaction now checks Saved placement for all six visual intents against the row read in the transaction, before clocks or mutation. A stale UI snapshot cannot edit a task moved to Saved.

The issuing Undo scope is captured before the first queued admission await and checked immediately after admission and inside the write. A waiting old-account intent cannot adopt the replacement scope.

Clearing dueDate disables notificationEnabled in the same write, including a legacy task whose date is already nil but whose flag is still enabled. The actual changed notification flag is public in TaskMutationField and participates in the same conditional inverse. A later flag edit refuses Undo; independent reminder-offset/description edits survive. Postcommit reminder scheduling also runs for a flag-only clear. A literal no-op still offers no receipt and writes nothing.

This follows the original visual saveEdits/EditorMerge contract. Original EditorMerge intentionally retains notificationSent, lastNotificationAt and snoozedUntil; those fields and all codec strategies remain unchanged. No App, Hanlin, server, separate task database or UI recovery engine is introduced.

## Native evidence

Tests ran on the owned Mac2 checkout and warm cache, Swift 6.4 / Xcode, jobs 2, nice 10. The native command and 900-second job budget were preserved. The alternate owned runner uses Darwin libproc and argv-only sysctl inspection after broad ps diagnostics hung; it never reads/prints process environments, changes limits or terminates foreign processes.

- Baseline undo-boundary-red: five functions / eleven parameterized cases on unchanged original product e62d96d. Thirty expected regression assertions failed; the non-notifying date-clear control passed. Finished 2026-12-05T22:01:17.693148+00:00. Original result SHA256 c0e84cef5da60de2b4e1d71ef13a80d312cccc713b6b477c835c7340aab8ee51; raw log 5550aceba7dd88f20cdb6aed0a47111b10cc941fde8bb8cfc7643eaee68b6bd3.
- Candidate undo-boundary-green: seven functions / thirteen cases PASS in one invocation, including the eleven new cases and only two directly affected prior due-clear/cancellation and independent-store cases. Finished 2026-12-05T22:03:06.834714+00:00. Runtime 0.384 seconds; compilation 16.47 seconds. Result SHA256 f826d61933dec2ac0ca4c6e1a50e99805e56592916e46a6e417223801a0492fe; raw log 8f73c12e4b6cd0a5139f09b7895113d7d42ea23a01dfec59c7d0798d38f9cda1.
- Both source manifests stayed identical during their invocations, direct children were reaped, and no process-group members remained.
- The deterministic queued-scope case holds the first original SQLite transaction at its injected clock, admits a second Store intent to the FIFO, invalidates the scope, then releases the first transaction. Neither action mutates the replacement scope.

Evidence root: /Users/m1/builds/gsd-next-core-a81ecac4-evidence. Original 147-plus-2, Wire50, sentinel24, prior Undo40 and accepted 24-hour evidence remain retained; no wholesale repeat or app/UI/TestFlight claim is made.
