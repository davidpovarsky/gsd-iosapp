# Remote Hanlin context revocation — 2026-12-05

The authenticated remote entry previously awaited interactive approval without retaining the original account/scene generation. A context change during that wait could still create a task and refill the receipt cache that setContext had cleared. The local entry already had an admission lease; the fix reuses that original lease for the remote entry and every original Store mutation boundary.

The fix captures the context and epoch before suspension, verifies admission after rich-state lookup and consent, and passes the same admission into perform. A read is checked again after its await. A known revocation before dispatch returns a refusal without an uncertain-write receipt. Actual committed writes keep their truthful result; success/error receipts are retained only in the unchanged epoch. Original consent, task IDs, SQLite/outbox, tools and post-commit uncertainty behavior remain authoritative.

## Source-bound evidence

Baseline d07b7e81275aaa7b4dbebf0dcfc073bc2cca359b changed tests only. Four cases (new generation, different account, A→B→identicalA and an identical-context reset) failed20 assertions on the original product. The two unchanged-context/cancellation controls passed. Baseline raw log:79f5fa05dbd4584646a85fb5693fcace4a2209078a54cd1970d12a883355e254.

Product331dd4f6dda3d42ecdcbb807196280246c5b7547 changes only GSDHanlinHost.swift:20insertions/9deletions. On genuine Apple Swift with original SDKf94 and locked dependencies, the candidate passed:

- New remote context suite:3functions/6cases, including all4 original failures.
- Original local/remote host contracts:7tests.
- Original bridge approval lifecycle:1test.
- Original rich-content tool suite:10tests.

This is21functions/24cases total, zero failures/skips, with all424 selected source inputs unchanged. XCTest8 completed in10.857s; Swift Testing13functions completed in3.210s. Total command29.500s. The 25 planning cases remain separately qualified on0a9, and were not blindly rerun.

Candidate raw log:e20f12df0dabe2cf9c9448b2352b131b1d2aa863d534c80c3ebb05d8aa7b5b13. Original full logs/results/input maps remain under /Users/m1/builds/gsd-next-cloud-evidence-a81ecac4/remote-admission-red-* and remote-admission-green-*. No personal account login, production write, new app release or whole-app UI success is inferred from this scoped native result.
