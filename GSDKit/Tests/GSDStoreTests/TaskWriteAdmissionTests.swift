import Foundation
import GRDB
import Synchronization
import Testing
@testable import GSDStore

struct TaskWriteAdmissionTests {
    private enum ExpectedFailure: Error { case failed }

    @Test func distinctMemoryWritersProgressWhileAnotherIsHeld() async throws {
        let firstWriter = try DatabaseQueue()
        let secondWriter = try DatabaseQueue()
        let admission = TaskWriteAdmission()
        let firstKey = TaskWriteAdmission.Key(firstWriter)
        let secondKey = TaskWriteAdmission.Key(secondWriter)
        #expect(firstKey != secondKey)

        let held = SavedMutationGate(.committed)
        let first = _Concurrency.Task {
            try await admission.withPermit(for: firstKey) {
                await held.pause(at: .committed)
                return 11
            }
        }
        #expect(await held.firstEvent() == "committed")
        do {
            let second = try await admission.withPermit(for: secondKey) { 22 }
            #expect(second == 22)
        } catch {
            await held.release()
            _ = try? await first.value
            throw error
        }
        await held.release()
        #expect(try await first.value == 11)
    }

    @Test func sameFileAliasesSerializeSuspendingOperations() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("task-admission-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("tasks.sqlite")
        let alias = directory.appendingPathComponent("alias.sqlite")
        let firstWriter = try DatabaseQueue(path: original.path)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: original)
        let secondWriter = try DatabaseQueue(path: alias.path)
        defer {
            try? secondWriter.close()
            try? firstWriter.close()
        }
        let keys = [TaskWriteAdmission.Key(firstWriter), TaskWriteAdmission.Key(secondWriter)]
        #expect(keys[0] == keys[1])
        let admission = TaskWriteAdmission()
        let counts = Mutex((active: 0, maximum: 0, completed: 0))
        let values = try await withThrowingTaskGroup(of: Int.self) { group in
            for number in 0..<12 {
                let key = keys[number % keys.count]
                group.addTask {
                    try await admission.withPermit(for: key) {
                        counts.withLock {
                            $0.active += 1
                            $0.maximum = max($0.maximum, $0.active)
                        }
                        await _Concurrency.Task.yield()
                        counts.withLock {
                            $0.active -= 1
                            $0.completed += 1
                        }
                        return number
                    }
                }
            }
            var values: [Int] = []
            for try await value in group { values.append(value) }
            return values.sorted()
        }
        #expect(values == Array(0..<12))
        let observed = counts.withLock { $0 }
        #expect(observed.active == 0)
        #expect(observed.maximum == 1)
        #expect(observed.completed == 12)
    }

    @Test(arguments: [false, true])
    func cancelledContenderNeverRunsAndDoesNotLoseTheNextPermit(cancelBeforeRequest: Bool) async throws {
        let writer = try DatabaseQueue()
        let key = TaskWriteAdmission.Key(writer)
        let admission = TaskWriteAdmission()
        let held = SavedMutationGate(.committed)
        let first = _Concurrency.Task {
            try await admission.withPermit(for: key) {
                await held.pause(at: .committed)
                return 1
            }
        }
        #expect(await held.firstEvent() == "committed")

        let requestGate = SavedMutationGate(.snapshot)
        let requested = AsyncStream<Void>.makeStream()
        let calls = SavedClockCounter()
        let contender = _Concurrency.Task {
            if cancelBeforeRequest { await requestGate.pause(at: .snapshot) }
            requested.continuation.yield(())
            requested.continuation.finish()
            return try await admission.withPermit(for: key) { calls.next() }
        }
        if cancelBeforeRequest {
            #expect(await requestGate.firstEvent() == "snapshot")
            contender.cancel()
            await requestGate.release()
        } else {
            var events = requested.stream.makeAsyncIterator()
            _ = await events.next()
            contender.cancel()
        }
        do {
            _ = try await contender.value
            Issue.record("Cancelled admission unexpectedly succeeded")
        } catch is CancellationError {
            // The holder remains suspended: cancellation cannot depend on its release.
        } catch {
            await held.release()
            _ = try? await first.value
            throw error
        }
        #expect(calls.count == 0)
        await held.release()
        #expect(try await first.value == 1)
        #expect(try await admission.withPermit(for: key) { 3 } == 3)
        #expect(calls.count == 0)
    }

    @Test func thrownOperationReleasesItsPermitWithoutReplacingTheError() async throws {
        let writer = try DatabaseQueue()
        let key = TaskWriteAdmission.Key(writer)
        let admission = TaskWriteAdmission()
        do {
            let _: Int = try await admission.withPermit(for: key) {
                throw ExpectedFailure.failed
            }
            Issue.record("Expected original operation error")
        } catch ExpectedFailure.failed {
        }
        #expect(try await admission.withPermit(for: key) { 7 } == 7)
    }

    @Test func cancelledHolderReleasesItsPermitWithoutRunningLateWork() async throws {
        let writer = try DatabaseQueue()
        let key = TaskWriteAdmission.Key(writer)
        let admission = TaskWriteAdmission()
        let entered = AsyncStream<Void>.makeStream()
        let lateCalls = SavedClockCounter()
        let holder = _Concurrency.Task {
            try await admission.withPermit(for: key) {
                entered.continuation.yield(())
                entered.continuation.finish()
                try await _Concurrency.Task.sleep(for: .seconds(30))
                return lateCalls.next()
            }
        }
        var events = entered.stream.makeAsyncIterator()
        _ = await events.next()
        holder.cancel()
        do {
            _ = try await holder.value
            Issue.record("Cancelled operation unexpectedly succeeded")
        } catch is CancellationError {
        }
        #expect(lateCalls.count == 0)
        #expect(try await admission.withPermit(for: key) { 9 } == 9)
    }
}
