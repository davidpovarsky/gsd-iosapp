# GSD dependency traversal — 2026-12-04

## Change and scope

The original GSDModel `DependencyGraph.wouldCreateCycle` used `Array.removeFirst()` and marked IDs visited only after dequeueing. A wide graph with many shared prerequisites therefore queued the same prerequisite once per incoming edge and repeatedly shifted a large array. On a valid synthetic graph of 5,000 tasks and 247,099 dependency edges, one negative cycle query took 23,109.08 ms.

The fix keeps the original model and public API. It uses an index into the queue, marks each ID when it is enqueued, and visits each reachable ID once. Each reachable edge is inspected once; queue operations no longer repeatedly move the remaining array. Existing self-reference, missing-ID, already cyclic graph, duplicate-ID and blocker/ready ordering behavior is preserved.

Base source: `0f9797b6261fef88090855c0f4a2d8126f80bea4`.
Branch: `perf/gsd-dependency-queue-20261204`.
Conversation: `conv-ffe07ff435bd42b8822960d4fe2aed3c`.
Worker: `agent-e1f176b10cc642a8a92c90a69a5cdda8`.
Worktree: `/mnt/development/projects/worktrees/gsd-dependency-queue-ffe07-20261204`.

Production changes are restricted to `GSDKit/Sources/GSDModel/DependencyGraph.swift`. Four tests were added to the existing dependency suite. No package, lockfile, native UI, SDK, store, network, production service or release artifact was changed.

## Native model validation

The original GSDKit package was transferred to an isolated Mac 2 directory, without generated caches. All 345 package files (2,084,848 bytes) were verified against `source-manifest.json` before building. The original Package.swift and Package.resolved were retained; the latter pins GRDB 7.12.0 at `92a554cd0d5e8d67cb18993c6054e73fe42c066c`.

Native host: `b9c3396a-d75c-4700-870e-9cb7387c97ae`, user `m1`.
Toolchain: Xcode 27.0 (27A266a), Apple Swift 6.4 (swiftlang-6.4.0.34.1), arm64 macOS 27.
Source/build directory: `/Users/m1/builds/gsd-dependency-ffe07f-20261204`.
Job: `job_332154b90fc5`.

The exact native command is in `native-result.json`. It uses the original package, an isolated scratch directory/cache, the existing resolved versions, and `--filter DependencyGraphTests`.

**PASS: 18 tests, one suite, exit 0.** The original 14 affected tests and four new edge regressions ran. Build and test elapsed 45.67 seconds; completed at 2026-12-04 05:37:27 UTC. The new cases cover shared prerequisites, pre-existing cycles with repeated/dangling edges, missing roots, and first-occurrence handling of duplicate task IDs.

The original full package compiled; only the dependency suite executed. Existing unrelated compiler warnings are preserved in the original log. There was no simulator or app UI run. The previously accepted 24-hour/core/UI evidence was not replayed.

## Focused algorithm performance

`probe.swift` is a separate Linux diagnostic. It compiles the exact production graph source with a small test-only Task value exposing the three fields read by that graph. This permits comparable algorithm measurements without pretending Linux can compile all Apple-localized GSDModel sources. Native correctness was separately verified above using the actual model.

Both versions used the same probe SHA-256 `25023ff8ba360ab13ad33b4624e094105322917ad786687a86df8a951d925941`, Swift 6.4.3 for Ubuntu 24.04 x86_64, and `-O -swift-version 6 -parse-as-library`. Every synthetic task has at most 50 dependencies, matching the domain limit. Timing excludes graph construction and covers a complete negative cycle query; positive deep-leaf and edge semantics assertions also pass.

| Tasks | Dependency edges | Original query | Corrected query |
| --- | --- | --- | --- |
| 1,000 | 47,299 | 468.94 ms | 6.03 ms |
| 5,000 | 247,099 | 23,109.08 ms | 44.59 ms |
| 10,000 | 496,899 | No completed measurement | 90.34 ms |

The 5,000-task result improved by about 518 times in this synthetic case. These are single-run algorithm measurements, not full application latency, account sync latency or device UI measurements.

The baseline batch completed the 1,000 and 5,000 cases and was terminated by the original 60-second outer job limit during the 10,000 case. Its native subprocess was verified no longer running. No 10,000 baseline duration, standalone timeout bound, or success is claimed. The timeout was not enlarged and the baseline was not replayed.

Original graph SHA-256: `e389d23bd9cc2bcd9e664f7f4f5d1f7a5171a4d5df1d2ee6ab43a0cabf1e92fc`.
Corrected graph SHA-256: `12d6c2bf449eeed1671f4970f8e07943dcb9e847d4a28efe578ebb1ee26c7769`.

The build and runtime JSON files retain exact commands, exit codes, per-case output and hashes. The reproducible probe source is committed; generated executables are retained outside Git at `/mnt/development/projects/evidence/gsd-dependency-ffe07f-20261204/`. The baseline build receipt records its original output path before the executable was moved there.

## Remaining acceptance

This change is ready for source integration by the completion coordinator. It does not complete GSD 52/TestFlight or the open native rich-content/UI gates, which remain with their existing owner. It does not address the separate Lorvex cloud-account snapshot performance issue.

The original native compiler/test output is preserved losslessly in native-dependency-tests.log.gz; evidence-integrity.json records its original and compressed hashes.
