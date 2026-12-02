# WatchOutbox failure atomicity

## Scope and branch qualification

This patch hardens the public `WatchOutbox` library on the current GSD product
branch, `codex/rich-content-20261129`, at
`3056324348c5c568692f3786482f8f56544a1c3b`. Its tree is
`eae53f82046b94001e056fe2130cb03fa347b333`, identical to the local source commit
`36208eb1303a23d5b5d9dbe6f3ba0369c7af6d38` used for the isolated checkout.
Asana RICH02/RICH06 identify this source as the delivered build 51. The older
`main` at `f49934cb7e0b3f7e9b6aea677608f963f61c8e3d` is not the publication target.

The current `WatchModel` already protects all three mutators by modifying a copy
and publishing it only after a successful save. This patch preserves those guards.
Its only `WatchModel` edit corrects the comment describing the library; reversing
that exact comment edit reproduces the original file byte for byte. This report
does not claim an exposed runtime defect in the current Watch app.

Branch and Asana evidence are in `branch-qualification.json`. The exact source
review found `WatchModel` to be the production consumer; other `WatchOutbox`
references were library code, tests and diagnostic scripts.

## Defect and repair

The original public methods changed `commands` before encoding and atomically
writing the file. If the container was absent, encoding failed, or the filesystem
rejected the write, the throwing operation still changed in-memory state. A direct
caller could observe or resend an unsaved command, lose a pending command from
memory, or enqueue a duplicate on retry.

Each mutator now prepares a candidate array. The private save method encodes and
writes that candidate, then assigns it to `commands` only after success. A thrown
error leaves the in-memory queue unchanged. Atomic file replacement remains the
existing Foundation operation. The public API, encoding, order, account scope,
legacy decoding and duplicate-ID behavior are unchanged. Removing an unknown ID
still attempts persistence and reports errors; acknowledgement with no matching
ID still performs no write.

This is failure atomicity for one value's operation. It does not introduce a
cross-process lock, concurrent-writer merge policy, `fsync` durability guarantee,
or repair of a file that was already corrupt.

## Actual native verification

Xcode 27.0 (27A266a), Swift 6.4, macOS 27.0 (26A428), user `m1`:

| Check | Observed outcome |
| --- | --- |
| Original library with 11 new regressions | Six expected failures, five compatibility passes, zero skips |
| Fixed library with the same test source | 11 passes, zero failures, zero skips |
| Actual four-file closure, Swift 6 strict concurrency, iOS 27 arm64 | Typecheck passed without diagnostics |
| Same closure, watchOS 26 arm64_32 with WatchOS 27 SDK | Typecheck passed without diagnostics |

The six baseline failures exercise a missing container, JSON encoding rejection,
failed add, failed remove, failed acknowledgement, and duplicate insertion after
a failed add is retried. Write denial is a real permission error in a uniquely
owned temporary directory, executed as a non-root user. The fixtures assert
unchanged memory, raw file bytes, reload state and applicable resend candidates.
Compatibility checks cover no-op acknowledgements, unknown removals, mutation
order, legacy and scoped command identity, and the current consumer's defensive
copy/publication pattern.

The isolated SwiftPM fixture compiles the actual `Quadrant`, `WatchAccountScope`,
`WatchCommand` and `WatchOutbox` files without source adaptations. It adds no
third-party dependency and does not compile the full app. Every input hash is
recorded in the raw results. The new test file also lives in the repository's
normal `GSDSnapshotTests` directory for later integration runs.

SwiftPM added `-swift-testing` to the requested XML filename. The first wrapper
looked only for the unsuffixed name and therefore reported a receipt-validation
failure despite the real baseline execution. That original result, runner and
complete log remain under `raw/baseline/`. `reconciliation.json` verifies all 11
unique terminal test identities, the exact six failures, the terminal 10-issue
summary, return code, and the preserved compiled-source copies. The fixed run
passed under the corrected strict terminal-log parser. During evidence collection,
the suffixed XML files were found and independently checked: they agree exactly
with both logs. The final runner recognizes that actual XML filename first;
`parser-verification.json` applies its exact parsing code to both retained runs
without rerunning Swift or changing any product/test source. Both original runners
and results remain preserved. There was one baseline and one fixed execution.

These are new focused library results. They do not replace historical full-suite,
native UI, Watch transport, physical-device, signing or release gates. No network,
notification, App Group, account, simulator or installed application was used.

## Reproduce

Use a fresh output directory for each execution. Build and evidence paths must be
outside the source checkout, and permission tests must run as a non-root user.

```bash
python3 scripts/source_integrity/watch_outbox/run.py \
  --source /absolute/path/to/gsd-source \
  --build-cache /absolute/path/to/owned-run/build-cache \
  --evidence /absolute/path/to/owned-run/evidence \
  --phase fixed
```

For baseline reproduction, use the pinned base source with this additive test
file and runner, and select `--phase baseline`. The command succeeds only when
the six expected defects and five compatibility passes are observed. Exact Apple
typecheck commands are retained in `raw/apple-typecheck.json`.

## Preservation, ownership and rollback

Before edits, the exact local HEAD ancestry was bundled, cloned into a new path,
and verified with `git fsck --full`. A second independent clone owns the repair.
The restored HEAD tree matched the authenticated GitHub tree above; all 1,248
tracked paths were checked out in the clean repair clone.

Bundle: `gsd-36208eb-head.bundle`, 79,549,710 bytes,
SHA-256 `cbaf7c04349ab48c17f66265cbfad52bcfd09da273d17b3c60146cf8a4adc6f3`.
The scope is this HEAD's history and tracked tree. It excludes other refs,
artifacts, and dirty or untracked workspaces. The original workspace's 101
pre-existing missing tracked assets were recorded and left untouched. The first
bundle attempt failed before creation because the owned output directory had the
wrong owner; only that directory's ownership was corrected before the successful
capture and restore.

The GCP repair checkout is under
`/mnt/development/sqc-runs/conv-f798ad9722874d4bb242a6a119c5eb8a/source-05/gsd/source`.
The Mac run is under `/Users/m1/builds/gsd-3056324-source05-f798ad97`, with distinct
`source`, `build-cache` and `evidence` siblings. Observed transfer and ownership
receipts are included. SOURCE-05 owns this bounded patch; PRO-01 owns publication
and independent blob/tree verification. No default-branch merge or release is
part of this handoff.

Rollback is a normal revert of the published repair commit. No stored-data
migration or wire-format rollback is needed. Retain the original tests and raw
failure evidence, and preserve the current `WatchModel` copy/publication guards.
