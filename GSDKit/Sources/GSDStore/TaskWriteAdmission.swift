import Foundation
import GRDB

/// Coordinates this process's atomic task transactions across writers for the
/// same file. SQLite and the original bounded retry still govern other writers.
actor TaskWriteAdmission {
    static let shared = TaskWriteAdmission()

    enum Key: Hashable, Sendable {
        case file(String)
        case writer(ObjectIdentifier)

        init(_ writer: any DatabaseWriter) {
            let path = writer.path
            if path.isEmpty || path == ":memory:" || path.hasPrefix("file:") {
                self = .writer(ObjectIdentifier(writer))
            } else {
                self = .file(URL(fileURLWithPath: path)
                    .standardizedFileURL.resolvingSymlinksInPath().path)
            }
        }
    }

    private struct Waiter {
        let ticket: UUID
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var owner: UUID
        var waiters: [Waiter] = []
    }

    private var states: [Key: State] = [:]

    func withPermit<Value: Sendable>(
        for key: Key,
        operation: @Sendable () async throws -> Value
    ) async throws -> Value {
        let ticket = UUID()
        return try await withTaskCancellationHandler {
            try await acquire(key: key, ticket: ticket)
            do {
                try _Concurrency.Task<Never, Never>.checkCancellation()
                let value = try await operation()
                release(key: key, ticket: ticket)
                return value
            } catch {
                release(key: key, ticket: ticket)
                throw error
            }
        } onCancel: {
            _Concurrency.Task { await self.cancel(key: key, ticket: ticket) }
        }
    }

    private func acquire(key: Key, ticket: UUID) async throws {
        try _Concurrency.Task<Never, Never>.checkCancellation()
        guard states[key] != nil else {
            states[key] = State(owner: ticket)
            return
        }
        try await withCheckedThrowingContinuation { continuation in
            guard var state = states[key] else {
                states[key] = State(owner: ticket)
                continuation.resume()
                return
            }
            state.waiters.append(Waiter(ticket: ticket, continuation: continuation))
            states[key] = state
        }
    }

    private func release(key: Key, ticket: UUID) {
        guard var state = states[key], state.owner == ticket else { return }
        guard !state.waiters.isEmpty else {
            states.removeValue(forKey: key)
            return
        }
        let next = state.waiters.removeFirst()
        state.owner = next.ticket
        states[key] = state
        next.continuation.resume()
    }

    private func cancel(key: Key, ticket: UUID) {
        guard var state = states[key],
              let index = state.waiters.firstIndex(where: { $0.ticket == ticket }) else { return }
        let waiter = state.waiters.remove(at: index)
        states[key] = state
        waiter.continuation.resume(throwing: CancellationError())
    }
}
