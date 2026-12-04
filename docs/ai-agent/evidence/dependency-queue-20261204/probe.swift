import Foundation

// Test-only task value for compiling the unchanged graph source on Linux.
// Only the graph's id/dependencies/completed interface is represented here.
// This executable does not validate GSDModel serialization, localization or storage.
public struct Task {
    public var id: String
    public var dependencies: [String]
    public var completed: Bool = false
}

@main
struct DependencyGraphScalingProbe {
    static func sharedGraph(count: Int) -> [Task] {
        precondition(count >= 1000)
        let leafIDs = (0..<50).map { "leaf-\($0)" }
        let dispatcherCount = (count + 48) / 49
        let pageCount = (dispatcherCount + 49) / 50
        let middleCount = count - 1 - pageCount - dispatcherCount - leafIDs.count
        let middleIDs = (0..<middleCount).map { "middle-\($0)" }
        let dispatchers = (0..<dispatcherCount).map { index in
            Task(id: "dispatch-\(index)", dependencies:
                Array(middleIDs.dropFirst(index * 49).prefix(49)))
        }
        let pages = (0..<pageCount).map { index in
            Task(id: "page-\(index)", dependencies:
                Array(dispatchers.dropFirst(index * 50).prefix(50).map(\.id)))
        }
        return [Task(id: "root", dependencies: pages.map(\.id))]
            + pages + dispatchers
            + middleIDs.map { Task(id: $0, dependencies: leafIDs) }
            + leafIDs.map { Task(id: $0, dependencies: []) }
    }

    static func checkSemantics() throws {
        let graph = DependencyGraph(tasks: [
            Task(id: "A", dependencies: ["B", "B", "missing"]),
            Task(id: "B", dependencies: ["C"]),
            Task(id: "C", dependencies: ["B"]),
            Task(id: "D", dependencies: [])
        ])
        precondition(graph.wouldCreateCycle(adding: "A", to: "C"))
        precondition(!graph.wouldCreateCycle(adding: "A", to: "D"))
        precondition(graph.wouldCreateCycle(adding: "A", to: "missing"))
        precondition(graph.wouldCreateCycle(adding: "unknown", to: "unknown"))
        precondition(!graph.wouldCreateCycle(adding: "unknown", to: "D"))
        do {
            try graph.validateAdd(dependency: "missing", to: "A")
            preconditionFailure("missing prerequisite accepted")
        } catch DependencyError.missingTask {}
    }

    static func main() throws {
        try checkSemantics()
        let count = Int(CommandLine.arguments[1])!
        let tasks = sharedGraph(count: count)
        precondition(tasks.count == count && Set(tasks.map(\.id)).count == count)
        precondition(tasks.allSatisfy { $0.dependencies.count <= 50 })
        let graph = DependencyGraph(tasks: tasks)
        let started = DispatchTime.now().uptimeNanoseconds
        let closesCycle = graph.wouldCreateCycle(adding: "root", to: "unreachable")
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        precondition(!closesCycle)
        precondition(graph.wouldCreateCycle(adding: "root", to: "leaf-49"))
        let result: [String: Any] = [
            "tasks": count,
            "edges": tasks.reduce(0) { $0 + $1.dependencies.count },
            "maxDependencies": tasks.map { $0.dependencies.count }.max()!,
            "acyclicTraversalMilliseconds": elapsed,
            "cycleAndMissingAndDuplicateSemanticsPassed": true,
            "nativeGSDModelAcceptance": false,
            "taskValueFixture": true
        ]
        print(String(decoding: try JSONSerialization.data(withJSONObject: result,
                                                          options: [.sortedKeys]), as: UTF8.self))
    }
}
