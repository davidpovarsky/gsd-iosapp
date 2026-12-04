# Existing time-entry count limit — 4 December 2026

## Scope and original authority

This patch adds three lines to `TaskStore.startTimer` on parent `83dbeb6555b0de505d40e7614fd3810d79e53abd`. It enforces the existing `FieldLimits.maxTimeEntries == 1000` using the existing localized `ValidationError.tooManyTimeEntries`. It introduces no new limit or text normalization.

The check runs on the current persisted task inside the previously reviewed atomic row/outbox transaction, after the original `TimeTracking.start` validation. A full closed history refuses entry 1001. Existing Saved-task and already-running errors retain priority. A missing task remains a no-op. The unchanged bounded transaction retry rereads the current history. Rejection rolls back without changing the row, pending/failed generation records, or callbacks.

Product source SHA-256:
- TaskStore.swift: `babbcb0ea44cec580e790d0672215a5e157a6daa6d417603b1ceaf54a23e155b`
- Unchanged TaskRepository.swift: `359c0c0513990a9d138dc9d43b6efd753f8cf120eeca4d79314390256e49073a`
- Unchanged TimeTracking.swift: `0acf040800d7780559b76777a68a41f4ba3848353487c40b2b085f02c0681a38`
- Unchanged Validation.swift: `6cea8df1881976c5d7068094fc087cfafb2b7cc668e6a806f8fa41c01a807623`

The exact new test source used for both clean RED and GREEN has SHA-256 `a28cfeac3c1414f2ff8e0316bccd8ccd95795dff539131187b64bc0117984e27`.

## Original native package verification

Both gates used the original GSDKit package and unchanged dependency lock in the reserved Mac2 workspace `/Users/m1/builds/gsd-dependency-ffe07f-20261204`. No simulator, release, existing agent job, broad accepted suite, or external account was used.

| Gate | Job | Actual exit | Outcome |
| --- | --- | --- | --- |
| Clean RED | 399c5ea0c2c8 | 1 | Four functions, seven parameter cases: one failed, six passed, four assertion issues |
| GREEN | c824cc2c3945 | 0 | Four functions, seven parameter cases passed |

The clean RED at 07:54:52 UTC shows the original implementation accepting entry 1001, changing the row and queue, and emitting a callback instead of the existing typed rejection. GREEN completed at 07:56:35 UTC. The genuine RED and GREEN used identical test bytes and direct product calls, with no test-client retry.

Covered cases:
- A current full history of 1000 closed entries rejects a start from a stale caller with zero entries. The complete persisted task, rich bytes, preexisting failed-generation queue entry, and callback count remain unchanged.
- A current history of 999 entries accepts exactly one new entry, preserving all prior entries and recorded time, with one queue item and callback.
- Already-running and Saved-task errors retain their original priority at the count limit.
- Stopping an active timer at the limit still closes the current entry, preserves history, handles nil/empty/visible notes as before, and sums seconds before flooring to minutes.

The 12.796-second GREEN test duration includes debug-mode construction and serialization of full embedded histories. This is a correctness gate, not a performance benchmark.

## Fixture failure preserved separately

The first attempt (job `3a6d41888417`, phase `time-entry-limit-red`) failed to compile the new fixture because the existing Task initializer requires its `richContent` argument after the other supplied arguments. No product tests executed. Only the fixture argument ordering was corrected before the clean RED; assertions and original product source were unchanged. Its exact original test bytes, command, result and raw compressed log are retained under `fixture-error-*`. This attempt is not product RED evidence.

## Exact evidence

Start and result JSON files include commands, toolchain, exact hashes, exit codes and timestamps. Transfer manifests bind the GCP source bytes to the Mac2 inputs. `native-log-transfer-proof.json` records the exact raw and compressed log hashes. Gzip files preserve the complete original output, including the large original RED assertion dump.

| Raw log | SHA-256 |
| --- | --- |
| Fixture compile error | `6a4f36733069576d34b757430d596a3b5b365fc6dad10431e94cce8c88a88b81` |
| Clean RED | `b02ff6c3c49519246ddaad670914d2d4723d1f9caa47a66ee00df3c8157a8f57` |
| GREEN | `33c3f5766b423320d71a2efe220f82e2af9cbbe66c5707fce2cfa434401a38ad` |

Ownership was refreshed in Asana/Git at 07:48:12 UTC and live Heartbeat/process inventory at 07:48:30 UTC. The native/rich/release owner remained active and excluded. Mac2 resources were checked before each gate.

## Remaining work

The separate Saved-transition split-read/write race remains open for a precise, coordinated design; this limit patch does not change Saved methods. Native UI, physical multiwindow acceptance, app signing, and TestFlight acceptance remain with their active owner. Prior long-duration and broad accepted test evidence is retained without replay. The parent coordinator handles integration and publication.
