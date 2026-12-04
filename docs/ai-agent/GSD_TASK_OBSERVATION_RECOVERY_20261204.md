# GSD task observation recovery — 2026-12-04

## Scope and native-owner contract

This change adds recovery to the task snapshot observer in `TaskStore`. It is based on `31d9cad642a891e648498740ff503920a934cc2c` (tree `4eab98332fd4a0b4f9de3901e6414b87dfdc2703`, equivalent public source `cb93e37a0867e8684e045b59487e5f0f77d5a4c9`).

Only `TaskStore.swift`, the focused observation test file, and this document change. The original repositories, queue, mutation operations, smart-view/archive observer loops, UI, SDK, and release lanes are unchanged.

The public contract is:

```swift
public enum TaskObservationState: Equatable, Sendable {
    case idle, observing, stopped, failed
}

public private(set) var taskObservationState: TaskObservationState
public func retryTaskObservation()
```

| State | Meaning |
| --- | --- |
| `idle` | This Store has not started its task observer. |
| `observing` | One observer handle is active, including the original bounded error backoff. |
| `stopped` | The stream finished cleanly, or its task was cancelled. |
| `failed` | Five consecutive stream errors exhausted the original retry budget. |

`retryTaskObservation()` starts only the task stream when no active handle exists. It does nothing while that observer or its backoff is active. The original `start()` also resumes a terminal task observer while retaining its existing handling of the other repositories.

`hasLoadedTasks` still becomes true only when an actual snapshot arrives, including an empty snapshot. A failure does not fabricate a successful empty load. The last snapshot and its loaded flag remain intact during failure, clean termination, and explicit retry. The original `tasks` → `hasLoadedTasks` → `onTasksChanged` publication order remains.

The VIZ/native owner owns the loading/error/retry presentation. The Store seam is delivered here; no UI acceptance or removal of the existing loading screen is claimed by this isolated change.

## Proven original failure

The original loop retained its completed `observerTask`. Every later `start()` returned at `guard observerTask == nil`, so five consecutive errors permanently prevented resubscription. This reproduced both before the first snapshot and after a previously delivered snapshot.

Original source: `8c005a6d31738cfe825824a0b7b8e63d270538408c31390b77a8a5182435df67`.

The original-interface fixture was frozen as `02503a0fb6ca45212a5c590934a4565f784d4fe9945198f9ce0a70d66b521c4d`. Its case bodies use only the original `start()` API. The actual original run executed six functions / eight cases:

- Two exhausted-error recovery cases failed after exactly five subscriptions and five terminations, followed by a single explicit `start()`.
- Two clean-stream restart cases failed. These are a separately specified lifecycle policy, not counted as database-error counterexamples.
- Four controls passed: the active-stream idempotence case and the three unchanged load-state/transient-error tests.

Swift Testing reported 22 issues. This is four failing cases, not 22 distinct product defects. The 1.2-second settling period follows the fifth stream termination and preserves the original final one-second backoff.

Original native result `cc5cfebb68d8050e8b01b5a1e8f86c1425cda6dc0ce21840cbae98c7d7eb1b7e`; raw log `8ccdbc9ee4cbfa578ffd408dbed017ae98a4b3e433ff4d29a4cdb0d02dfa0185`; classification `cd4df4eb226cf1cd521c7e2172e20d85ad7d7bb4cb95d9b38073bfa3f4114a7a`.

## Implementation and reentrancy

The original five-error bound, the one-second delay after every error including the fifth, the reset on a successful snapshot, and the weak Store capture remain unchanged.

The active handle is installed before publishing `observing`. A synchronous Observation callback therefore cannot create a duplicate subscription at initial publication.

One terminal cleanup clears the finished handle before publishing `stopped` or `failed`. A synchronous terminal-state callback can start a replacement. After the outer terminal setter completes, the Store restores `observing` if a replacement handle was installed. There is no later handle clear or await that could remove that replacement. Cancellation remains distinct from failure, and the task does not hold the Store strongly across stream iteration or backoff.

Candidate source `1f85fe81de68f8e8da109fe228fc8c76fb10c07f960ecc27350c743faa22ac66` reverses exactly to the original through four isolated spans; proof `59b47e65851eb9057448e16cadbce3880d2d2b89cc8ca15b6fcf8e87b09a3158`.

## Focused validation

The candidate executed **12 functions / 17 cases: all passed**, exit 0 at 19:28:06 UTC. Test runtime was 8.370 seconds. Raw log `6ffeae53bfe6c1b16f68a6957a4c660c1b655f101e990176f30f080315d640e3`; native result `8b32db7791f77bb4b119e47f51ffe17341b023ee0c72b1d2a534b0c34ebaed20`. A fresh 19:29:43 UTC check found supervisor 10444 and child 10452 absent and the entire child session empty; no cleanup signal was used.

The candidate test source is `fee92bf121d7cff11a929ed91596730fb1faf69559df9592036d461156162dbb`. The original case block remains byte-identical (`60be01d5c45f238bdc56dded62bffd11d283e8eeccca33fd5e6f3792ebbc69b3`). Six additional functions / nine cases exercise:

- Public idle/observing/failed transitions, retained snapshots, and explicit recovery.
- Synchronous replacement from both clean and failed terminal publications.
- Synchronous retry during initial observing publication.
- Task-only retry leaving smart-view and archive subscriptions unstarted.
- Store release and cancellation during an open stream and during backoff.
- Resetting the consecutive-error budget after a snapshot, allowing nine subscriptions across two error sequences.

The same selected original Package target runs with one build job in an isolated existing workspace, build directory, and cache. All 377 source/resource/pin inputs are bound before and after each run. Only the Store and the focused fixture differ between the original and candidate manifests. Other processes and native-owner paths are untouched. Existing accepted broad suites, endurance runs, and UI gates are not repeated.

The previous accepted AutoArchive Products were preserved before compilation, with a separate-inode copy and identical before/copy/after manifest `4cb1a6d6d9c2615e0e881266681b09101d6d6159720b26658e61615f2ac742ab`.

## Evidence and remaining boundaries

Durable evidence:
`/mnt/development/projects/evidence/gsd-task-observation-recovery-ffe07f-20261204`.

The packet includes the original source/fixture, allocation and ownership records, exact patch reversal, both full input manifests, raw native logs and results, process closure, and source/peer review receipts. Native execution uses Apple Swift 6.4 on Mac2; no iOS, TestFlight, UI, or production-environment acceptance is inferred.

The separate atomic desired-completion API and canonical planned-date model remain subsequent scopes. Other observer loops and the previously retained Saved contention/reminder-ordering limitations are unchanged.
