# GSD atomic write admission — implementation plan

Status: native repository candidate qualified; app and release acceptance remain open.
Owner: GSD-LORVEX-COMPLETION-PRO, root agent in conv-ffe07ff435bd42b8822960d4fe2aed3c.
Base: 904bd53a8966f7acae6c42d3fa7d25e7d7d75e00.

## Goal and existing evidence

The retained original full desired-completion gate passed39/41 and remains a recorded failure on its original source. One independent-pool request threw SQLITE_BUSY at BEGIN IMMEDIATE; the bulk failure's exact cause was not logged. The nine traced diagnostic cases do not supersede that failure. This work addresses avoidable writer competition between the same process's canonical atomic repository mutations. It does not reinterpret the unknown failure.

GRDB serializes writes per DatabaseWriter. GSD already keeps task transforms, current-row/graph/generation validation and outbox/successor persistence inside one original write transaction. The two atomic repository paths share a bounded four-attempt BUSY/LOCKED retry with10/20/40ms pauses. Distinct pools on one file have distinct writer queues.

## Scope and authorization

This is a nontrivial concurrency change under the owner's standing instruction to fix remaining defects and deliver qualified code autonomously. No extra owner permission is needed. Exact source ownership is TaskRepository.swift, a new TaskWriteAdmission.swift, a new TaskWriteAdmissionTests.swift and this document. TaskStore, AppDatabase/configuration, migrations, model, UI, SDK, sync engines and release jobs stay with their current owners.

Use one internal cancellable admission queue keyed to the original writer's canonical file path; private memory/temporary/URI writers retain writer identity so unrelated databases cannot share an accidental key. Resolve ordinary filesystem symlink aliases. Keep no database connection or user row in the registry. Remove idle admissions so opening arbitrary databases does not grow a permanent map.

Only the two existing canonical atomic task transactions participate. Each admitted operation still uses its own original GRDB writer, transaction and four-attempt retry. Other repository writes and external processes retain their original behavior. This is not a new persistence engine, global writer replacement or cross-process mutex.

## Required behavior

- Same-file participating operations enter in admission order and do not race each other's SQLite writer admission.
- Different database files and distinct private in-memory writers can progress independently.
- Cancellation before admission or while queued must return cancellation, release queue ownership exactly once and never start the transaction later.
- Success, ordinary error and cancellation of an admitted operation all release the next waiter.
- Current-row revalidation, no-op semantics, completion/recurrence effects, queue identity checks, bound/unbound outbox policy and atomic rollback remain in their existing transaction bodies.
- Existing external-writer contention keeps its bounded original retries and final error; no busy-timeout increase or automatic infinite retry.
- The original closure must remain cancellation-aware before a transaction starts; do not detach the mutation operation.

## Verification before delivery

The retained native39/41 full failure is the original counterexample, not rerun as a baseline. Add narrowly targeted admission lifecycle tests and rerun the affected41-case desired-completion cohort on the candidate. Reuse the original external contention/retry/cancellation controls for the changed entry seam, without repeating the unrelated original suites or soaks. Keep exact case names/assertions, source manifests, process closure and original failed receipts.

The current41 fixture includes prior diagnostic tracing; source changes to that fixture are not allocated. Any candidate pass must identify this exact fixture and must not claim that tracing itself proves causality. Deterministic queue/cancellation controls must establish the new mechanism separately.

Native staging uses a new private Mac path and source/download repositories copied from the closed original GSD package only after fresh custody checks. Do not copy compiled PCM/PIF caches or mutate its source, frozen failed Products or other owners' native jobs.

## Acceptance limits

A full candidate pass qualifies this internal repository contract on the pinned sources. It does not prove true2/3/4 OS windows, other-process success, arbitrary nonparticipating writes, UI/device acceptance or TestFlight. QL-11 parent remains open until its actual product requirements pass.

## Candidate result — 4 December 2026

The first candidate execution passed all 27 selected functions and 52 cases on native Apple Swift 6.4: the unchanged full 41-case desired-completion cohort, the original five external-writer retry/cancellation controls, and six new admission lifecycle cases. The retained original 39/41 failure remains historical evidence; the candidate result supersedes its two failures only for this exact repository contract and source set. It does not establish the previously unlogged bulk failure's historical cause.

The new controls cover distinct private memory writers, ordinary filesystem symlink aliases, cancellation before and after a contender requests admission, an admitted operation throwing its original error, and cancellation of the holder. The after-request cancellation case establishes eventual cancellation with no late operation; it does not instrument or prove that an internal waiter was already registered.

The isolated build and selected test both exited zero. All 380 source files were verified before and after each phase. Both child sessions were reaped with no remaining members and no cleanup signals; the supervisor was also absent afterward. The fresh build used a 600-second infrastructure limit, and the selected tests retained their original 180-second bound. No unrelated suite or accepted soak was repeated.

Evidence is retained at `/mnt/development/projects/evidence/gsd-task-write-admission-ffe07f-20261204` and the matching Mac workspace. Key SHA-256 identities:

- Candidate source manifest: `646f4145ab7998f3e77a191daa3e50205f2448d347c3d81cd5aaacc960d68278`.
- Native result: `3b420cbbdae80976f45eedc649a68b86d97fc9c16309752aae0a6f877c94e9eb`.
- Native raw log: `fd61f0f7f2a69e180ed9874089a7296dcf2b21718b1944d0d6917b97b3b371dd`.
- Build raw log: `397bf6bfe8d17793067270b4423709fa289e4a65a71050e163a231f01597b5be`.
- Independent source review: `207a6db560b91fd296be1f4ed158ed52efdb364d006019097bb69643a991dee7`.
- Closed Products preservation: `34818d63c8d1176d5e883e98d98ccc48921875d0397bd1fb833cc72763e4b9e9` (204 regular files, 153,337,635 bytes, source/copy/source metadata and content equality, independent regular-file inodes).

The three compiled source/test files remain exactly those reviewed and run. This document's result section was added after execution. App builds, physical multiwindow behavior, device UI and release acceptance remain with their existing owners.
