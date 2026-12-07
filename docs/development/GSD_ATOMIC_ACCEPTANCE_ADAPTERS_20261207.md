# Original atomic repository acceptance adapters

Task: https://app.asana.com/0/0/1221246507449042
Owner: root conv-c301f03200624144b2dfbfffdd80bc58.
Base: 8fd762be928dbf6cc565b15c0de23395c9bb2d1a.
Branch: fix/gsd-atomic-acceptance-adapters-c301f032-20261207.

## Actual baseline

The three standalone acceptance decorators still matched their November 29 versions. They inherited the deliberately refusing defaults for original atomic mutation and dataset operations. The production application constructs the real GRDB repository directly; this is an acceptance-adapter gap, not evidence of the same failure in that constructor.

The unchanged current source ran on Mac1, macOS27 / Xcode27 / Swift6.4, from17:08:33 to17:10:59 UTC on December7. Sentinel job_80ac38286384 exited1. Exact original GRDB92a554cd0d5e8d67cb18993c6054e73fe42c066c was clean and all source inputs stayed unchanged.

| Original program | Actual baseline result |
| --- | --- |
| Notification scope | All9 cases executed:5PASS/4FAIL. Matching Complete did not persist; the obsolete second fetch was never reached; two dataset cases threw unsupportedRepository. |
| App Intent scope | First case passed; valid completion then threw unsupportedRepository and program exited2 before completing the other7 case results. |
| Watch mutation gate | Five passed, the internal Store drain assertion failed, then unsupportedRepository ended execution before the remaining2 case results. |

Uncompleted cases are neither assertion failures nor passes/skips. Raw stdout/stderr, input manifests and receipts remain under /Users/m1/builds/gsd-lorvex-root-evidence-c301f032/atomic-acceptance-adapters/baseline-8fd762be-r2. Adjacent baseline JSON binds their exact hashes and events. It is a historical baseline receipt; later candidate results require a separate exact-source receipt.

The preceding job_768977f499ef exited64 before compilation, with zero cases: the installed mac-storage build command always invokes xcodebuild despite argparse naming its remainder command. That routing failure is retained in baseline-8fd762be-r1. R2 used a job-local SwiftPM adapter through the same original managed plan, workspace flock, lease registry, disk admission, audit and dependency-keyed cache. No shared supervisor source, permission or policy changed. Supervisor SHA256612cb6b337fb1d7dca01f2d9bf361cc7d6462c6297431c2717528918a20bc2b9.

## Candidate source

All6 current atomic/dataset requirements delegate as complete calls to the same real GRDB base: single-row mutation, completion/successor, receipt-bearing mutation, dataset read/import/erase. Original closures, queue identity, results and errors pass through. No fetch/upsert/outbox reconstruction or GSDKit/application source edits.

The actual TaskStore completion calls mutateTaskAndInsertSuccessor. Completion drain fixtures now suspend at that method's entry after real handler/intent and Store admission but before acquiring GRDB or the Store write-admission lock. No transaction is held while waiting. App Intent account-switch checks retain their original post-read barrier; create retains the original upsert barrier. Notification open/read-error barriers are unchanged. Reset delegates the real eraseDataset transaction.

All9 notification,8 App Intent and8 Watch identities and original wait budgets remain. The only assertion spelling change is internalRead to internalMutation at the relocated completion hold. Closed admission, no premature erase, account/dataset refusal, exactly-once notification completion and no late task/outbox write remain asserted. Existing tolerated operation errors in the original probes were not introduced by this patch.

Watch capture-replay composes declarations from the Watch gate prefix but constructs StoreRig with default nil suspension, selecting original GRDB directly. Its replay persistence path/assertions are unchanged; no new replay run is claimed.

## Notification runner

scripts/check_notification_scopes.py implements the existing documented9-case native contract. It compiles the complete exact fixture in two targets: explicitly flagged foreground UIApplication surface and original executable. Production Inbox/WatchMutationGate copies are byte-identical, GSDKit/resolved dependency original. This documented platform surface does not replace persistence, handlers or admission logic.

The runner enforces the exact ordered9 identities, all successful assertions, clean locked GRDB and unchanged source. It clears inherited case selection, sets only the documented fixture-admission flag, keeps raw timeout output and refuses evidence overwrite.

## Acceptance status at candidate publication

Candidate native25 gate NOT_RUN. Independent read-only review of the five modified original files found no blocking issue. Source review and baseline execution are not candidate acceptance. The new runner already correctly reported all9 original baseline outcomes; its independent review and candidate receipt are recorded separately.

Next: coordinated sequential9+8+8 using --jobs1 in the owned original SwiftPM cache; preserve first attempt and source/dependency receipts. Only terminal25 passes qualify this scoped task. Physical notification delivery, Siri/Shortcuts system host, physical WatchConnectivity and broad app/QL11 acceptance remain separate.

## Terminal candidate result — 2026-12-07 17:21:30 UTC

Exact candidate a6af26fc7032101839847228e6214ebe676fc9cf passed the first
complete native run: Notification9/9, AppIntent8/8, Watch8/8, zero failures,
skips or incomplete case results. Sentinel job_c054d645a2dc ended exit0.
Root independently reread all case events, raw logs, source hashes and exact
clean GRDB; the adjacent ACCEPTANCE.json contains that source-bound readback.

Candidate receipts: Notification2e5992670ea1933456e94326f764c6d882ac7dab56bb41884dfd9f2c5a249f3f,
Intent87b2378736f548b84c43240dac4c15a66d93106814da59dedb46c3539a095527,
Watch75169f44da3815a1501d47745bddd066e18a5c491120fd34062feb9211b89a46.
Aggregate result SHA256e6274e732cf6888a6dd8d7e622513892933c321c8a39c78e3c39d9fc0c87ceaf.
Independent complete six-file review SHA256ce9beb26c8feb00c4f7eacbb41049b00a8843de9ea110b197b750ef74fe81e16.

All three baseline executables were APFS-cloned and SHA/mode-verified before
the warm candidate replaced their cache products. Candidate executables were
also independently copied and verified after success. Original failures remain
separate. App and GSDKit source stayed byte-identical to8fd throughout this fix.
Closed evidence sealing and encrypted archive readback are the next retention
step; they are not claimed complete here. No additional rerun is needed for
this test-only source; broad UI, physical-system and release gates remain open.


## Encrypted archive and independent restore

Completed 7 December 2026 at 17:46:43 UTC. A single immutable upload produced a 78,879,007-byte archive with SHA256 5fdf7d6fbca986a7afd7b5d6f0e6759b150d3437c8e39fd8a1909e90f0d82b93 at dev_archive_crypt:evidence/GSD/c301f032-atomic-acceptance-a6af26fc/gsd-atomic-acceptance-a6af26fc-c301f032.tar.gz.

Independent get and extraction verified all 145 payload entries, file bytes, modes, symlinks and empty xattr/ACL/flag state. The nested source export was extracted and all 1,674 versioned files matched the exact Git blob IDs and modes at evidence commit350acd7. The original RED runs, first routing error xcresult, complete GREEN25/25 evidence, six actual acceptance executables, source review, full source and unchanged managed helper are preserved. Original evidence remains intact.

The first local receipt parser rejected rclone NOTICE lines after the successful immutable upload; job327edadb0ba0 remains ERROR. No upload was repeated. Independent recovery job21b672170dd0 parsed the actual helper receipt and completed get/restore with PASS. Its exact receipt is linked in [archive proof](GSD_ATOMIC_ACCEPTANCE_ADAPTERS_ARCHIVE_20261207.json), SHA256 ae9069f3c1f59015f9cd20bd019e9940d35680ccde0686cd8e6e12d07d27d923.

This closes only the original9+8+8 acceptance-adapter scope. App/GSDKit remain byte-identical to baseline8fd762be; physical Notifications/Siri/WatchConnectivity, all broader QL11 and current UI/release gates are separate.
