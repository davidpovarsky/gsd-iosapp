import Foundation
import GSDModel
import GSDStore
import HanlinAgentCore
import HanlinHostContracts
import HanlinPlatformContracts
import HanlinPresentationKit

/// The app must display an actual user approval before this callback returns true.
/// False is the safe default. Model-side approvals are NOT authorization to mutate GSD.
public struct GSDHanlinWriteRequest: Sendable {
    public let tool: String
    public let taskIDs: [String]
    public let description: String
    public init(tool: String, taskIDs: [String], description: String) {
        self.tool = tool; self.taskIDs = taskIDs; self.description = description
    }
}

public struct GSDHanlinArguments: Decodable, Sendable {
    public var id: String?
    public var ids: [String]?
    public var query: String?
    public var status: String?
    public var presentation: String?
    public var limit: Int?
    public var title: String?
    public var description: String?
    public var source: String?
    public var plainText: String?
    public var richSource: String?
    public var richPlainText: String?
    public var clearRichContent: Bool?
    public var resetState: Bool?
    public var richResetState: Bool?
    public var urgent: Bool?
    public var important: Bool?
    public var dueAt: String?
    public var clearDue: Bool?
    public var plannedAt: String?
    public var clearPlanned: Bool?
    public var tags: [String]?
    public var estimateMinutes: Int?
    public var completed: Bool?
    public var subtaskId: String?
    public var dependencyId: String?
    public var quadrant: String?
    public var date: String?
    public var rank: Int?
    public var clear: Bool?
    public var notes: String?
}

public struct GSDHanlinRemoteToolResult: Sendable {
  public let text: String
  public let isError: Bool
  public init(text: String, isError: Bool) { self.text = text; self.isError = isError }
}

/// A real HanlinHostIntegration over GSD's TaskStore and SQLite. All writes use the
/// same GSD services as the UI, including synchronization, reminders and recurrence.
/// No parallel task database and no model-constructed SQL are involved.
public actor GSDHanlinHost: HanlinHostIntegration {
    public nonisolated let apiVersion = HanlinAPIVersion(major: 1, minor: 1)
    public typealias WriteAuthorizer = @Sendable (GSDHanlinWriteRequest) async -> Bool
    private let store: TaskStore
    private let writeAuthorizer: WriteAuthorizer
    private var activeContext: HanlinHostContext
    private var localContextEpoch = UUID()
    private struct LocalInvocationAdmission: Sendable {
        let epoch: UUID
        let context: HanlinHostContext
        let invocationID: String
    }
    /// Only thrown at a proven boundary before this Host enters its first Store mutator.
    private enum LocalAdmissionError: Error { case revoked }
    private var cancelled: Set<String> = []
    private var results: [String: HanlinHostExecutionResult] = [:]
    private var remoteReceipts: [String: GSDHanlinRemoteToolResult] = [:]

    public init(store: TaskStore, context: HanlinHostContext,
                writeAuthorizer: @escaping WriteAuthorizer = { _ in false }) {
        self.store = store; self.activeContext = context; self.writeAuthorizer = writeAuthorizer
    }

    /// Invalidate old scene/account sessions rather than allowing an AI run to mutate
    /// data after an account switch.
    public func setContext(_ context: HanlinHostContext) {
        localContextEpoch = UUID()
        activeContext = context
        results.removeAll()
        remoteReceipts.removeAll()
    }

    public func context(for session: HanlinHostSession) throws -> HanlinHostContext {
        guard session.context.namespace == activeContext.namespace else { throw HanlinHostError.staleContext }
        return activeContext
    }

    public func catalog(for context: HanlinHostContext) throws -> HanlinHostCatalog {
        guard context == activeContext else { throw HanlinHostError.staleContext }
        return try GSDHanlinToolCatalog.catalog(for: context)
    }

    public func cancel(_ invocation: HanlinToolInvocationID) {
        cancelled.insert(invocation.rawValue)
    }

    public func open(_ destination: HanlinHostDestination) throws -> HanlinHostNavigationResult {
        guard destination.context == activeContext else { throw HanlinHostError.staleContext }
        // Without exact mounted-scene acknowledgement, the SDK must NOT report "presented".
        return .queued(requestID: destination.requestID, context: activeContext)
    }

    public func execute(_ invocation: HanlinHostInvocation,
                        progress: @escaping HanlinHostProgressHandler) async throws -> HanlinHostExecutionResult {
        let request = invocation.request
        // Capture before validation/consent can suspend. A -> B -> identical A cannot revive it.
        let admission = LocalInvocationAdmission(epoch: localContextEpoch,
            context: invocation.session.context, invocationID: request.id.rawValue)
        guard invocation.session.context == activeContext else {
            return failed(invocation, "The tool or context is no longer valid", effect: .notDispatched)
        }
        if let prior = results[request.id.rawValue] {
            guard prior.context == invocation.session.context else {
                return failed(invocation, "The tool or context is no longer valid", effect: .notDispatched)
            }
            // A later cancellation cannot erase an already-committed receipt in this context.
            return prior
        }
        guard !cancelled.contains(request.id.rawValue),
              request.routingTableRevision == .init(1),
              invocation.expectedRevision == nil,
              let spec = GSDHanlinToolCatalog.specs.first(where: { $0.alias == request.aliasUsed }),
              let schema = try? spec.schemaJSON() else {
            return failed(invocation, "The tool or context is no longer valid", effect: .notDispatched)
        }
        let original: Data
        if let supplied = invocation.originalArgumentsJSON {
            original = supplied
        } else {
            original = try request.arguments.canonicalJSONData()
        }
        do {
            try HanlinHostSchemaValidation(schemaJSON: schema).validate(argumentsJSON: original)
        } catch {
            return failed(invocation, "Invalid tool parameters", effect: .notDispatched)
        }
        let args: GSDHanlinArguments
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            args = try decoder.decode(GSDHanlinArguments.self, from: original)
        } catch {
            return failed(invocation, "Tool parameters could not be decoded", effect: .notDispatched)
        }

        do {
            try Self.validateRichArguments(args, tool: spec.alias)
            try Self.validatePlanningArguments(args, tool: spec.alias)
            try await validateRichState(args, tool: spec.alias)
            try requireLocalAdmission(admission)
        }
        catch LocalAdmissionError.revoked {
            return failed(invocation, "The tool or context is no longer valid", effect: .notDispatched)
        }
        catch { return failed(invocation, error.localizedDescription, effect: .notDispatched) }

        if spec.writes {
            let approval = GSDHanlinWriteRequest(
                tool: spec.alias, taskIDs: args.ids ?? args.id.map { [$0] } ?? [],
                description: "\(spec.title): \(args.title ?? args.id ?? String(localized: "several tasks"))" + Self.richStateSummary(args, tool: spec.alias))
            // Explicit host consent, even if the provider/tool loop granted its own approval.
            let allowed = await writeAuthorizer(approval)
            guard allowed, localAdmissionIsCurrent(admission) else {
                return failed(invocation, "The change was not approved", effect: .notDispatched)
            }
        }

        do {
            try requireLocalAdmission(admission)
            let json = try await perform(spec.alias, args, localAdmission: admission)
            // A completed DB commit must remain committed even if the caller stops
            // waiting. Never label a post-commit cancellation as rollback.
            let response = HanlinHostExecutionResult(
                result: .init(invocationID: request.id, logicalToolID: request.logicalToolID,
                              outcome: .completed([.text(json)]), completedAt: .now),
                effectState: spec.writes ? .confirmedCommitted : .confirmedNoEffect,
                context: invocation.session.context,
                reconciliationReference: spec.writes ? request.id.rawValue : nil)
            if admission.epoch == localContextEpoch { results[request.id.rawValue] = response }
            return response
        } catch LocalAdmissionError.revoked {
            return failed(invocation, "The tool or context is no longer valid", effect: .notDispatched)
        } catch {
            // GSD bulk operations may partly succeed. Do not blindly retry a write.
            let response = failed(invocation, spec.writes
                ? "Write outcome needs reconciliation before retry"
                : "Task read failed", effect: spec.writes ? .uncertain : .confirmedNoEffect)
            if admission.epoch == localContextEpoch { results[request.id.rawValue] = response }
            return response
        }
    }

  /// Entry for an authenticated HTTPS bridge. It reuses the exact local
  /// Hanlin tool catalog, schema validator, canonical GSD Core service
  /// and mandatory interactive write authorizer. No second task engine.
  ///
  /// The remote request ID is an idempotency key for re-delivered commands.
  public func invokeRemoteTool(
    name: String, argumentsJSON: Data, remoteRequestID: String
  ) async -> GSDHanlinRemoteToolResult {
    let admission = LocalInvocationAdmission(epoch: localContextEpoch,
        context: activeContext, invocationID: remoteRequestID)
    if let previous = remoteReceipts[remoteRequestID] { return previous }
    guard remoteRequestID.utf8.count >= 12, remoteRequestID.utf8.count <= 128,
          argumentsJSON.count <= HanlinRichDocument.maximumDocumentBytes * 2,
          let spec = GSDHanlinToolCatalog.specs.first(where: { $0.alias == name }),
          let schema = try? spec.schemaJSON() else {
      return .init(text: "Invalid remote tool or request identity", isError: true)
    }
    do {
      try HanlinHostSchemaValidation(schemaJSON: schema)
        .validate(argumentsJSON: argumentsJSON)
    } catch {
      return .init(text: "The tool parameters do not match the declared schema", isError: true)
    }
    let args: GSDHanlinArguments
    do {
      let decoder = JSONDecoder()
      decoder.keyDecodingStrategy = .convertFromSnakeCase
      args = try decoder.decode(GSDHanlinArguments.self, from: argumentsJSON)
    } catch {
      return .init(text: "Cannot decode arguments", isError: true)
    }

    do {
      try Self.validateRichArguments(args, tool: name)
      try Self.validatePlanningArguments(args, tool: name)
      try await validateRichState(args, tool: name)
      try requireLocalAdmission(admission)
    } catch LocalAdmissionError.revoked {
      return .init(text: "The tool or context is no longer valid", isError: true)
    } catch { return .init(text: error.localizedDescription, isError: true) }

    if spec.writes {
      let request = GSDHanlinWriteRequest(
        tool: name,
        taskIDs: args.ids ?? args.id.map { [$0] } ?? [],
        description: spec.summary + ": " +
          (args.title ?? args.id ?? String(localized: "current selection")) + Self.richStateSummary(args, tool: name))
      guard await writeAuthorizer(request) else {
        return .init(text: "Change declined or cancelled on the iPad", isError: true)
      }
    }
    do {
      try requireLocalAdmission(admission)
      let value = try await perform(name, args, localAdmission: admission)
      // A revoked read must not escape into a later account. A committed write remains
      // truthful, but its receipt must never refill a cache cleared by setContext.
      if !spec.writes { try requireLocalAdmission(admission) }
      let result = GSDHanlinRemoteToolResult(text: value, isError: false)
      if admission.epoch == localContextEpoch {
        if remoteReceipts.count >= 250 { remoteReceipts.removeAll() }
        remoteReceipts[remoteRequestID] = result
      }
      // Canonical TaskStore hooks update the original UI and sync.
      return result
    } catch LocalAdmissionError.revoked {
      return .init(text: "The tool or context is no longer valid", isError: true)
    } catch {
      // A native write can commit before a later error: do not silently retry.
      let result = GSDHanlinRemoteToolResult(
        text: spec.writes
          ? "Write outcome uncertain. Read the task in GSD before attempting it again."
          : "Task read failed: " + error.localizedDescription,
        isError: true)
      if admission.epoch == localContextEpoch { remoteReceipts[remoteRequestID] = result }
      return result
    }
  }

    private func failed(_ invocation: HanlinHostInvocation, _ message: String,
                        effect: HanlinHostEffectState) -> HanlinHostExecutionResult {
        .init(result: .init(
            invocationID: invocation.request.id, logicalToolID: invocation.request.logicalToolID,
            outcome: .failed(.init(code: effect == .notDispatched ? .permissionDenied : .nativeFailure,
                                   userMessage: message)), completedAt: .now),
              effectState: effect, context: invocation.session.context,
              reconciliationReference: effect == .uncertain ? invocation.request.id.rawValue : nil)
    }

    private func localAdmissionIsCurrent(_ admission: LocalInvocationAdmission) -> Bool {
        admission.epoch == localContextEpoch && admission.context == activeContext
            && !cancelled.contains(admission.invocationID) && !_Concurrency.Task<Never, Never>.isCancelled
    }

    private func requireLocalAdmission(_ admission: LocalInvocationAdmission?) throws {
        // The original admission lease is shared by local and authenticated remote entry points.
        guard let admission else { return }
        guard localAdmissionIsCurrent(admission) else { throw LocalAdmissionError.revoked }
    }

    private func perform(_ tool: String, _ a: GSDHanlinArguments,
                         localAdmission: LocalInvocationAdmission? = nil) async throws -> String {
        switch tool {
        case "list_tasks":
            var tasks = try await store.fetchAllTasks()
            if a.status == "open" { tasks.removeAll { $0.completed } }
            if a.status == "completed" { tasks.removeAll { !$0.completed } }
            if let quadrant = a.quadrant, let q = Self.quadrant(quadrant) {
                tasks.removeAll { $0.quadrant != q }
            }
            if let query = a.query {
                tasks.removeAll { !$0.title.localizedStandardContains(query) &&
                    !GSDRichContent.searchableText(for: $0).localizedStandardContains(query) &&
                    !$0.tags.contains(where: { $0.localizedStandardContains(query) }) }
            }
            return try Self.encode(tasks.prefix(a.limit ?? 100).map(TaskSummary.init))
        case "get_task":
            guard let id = a.id, let task = try await store.fetchTask(id: id) else {
                throw HanlinHostError.invalidArguments
            }
            return try Self.encode(task)
        case "show_task_workspace":
            let tasks = try await store.fetchAllTasks()
            let request = try GSDTaskWorkspaceRequest.validated(
                presentation: a.presentation, title: a.title, taskIDs: a.ids, tasks: tasks)
            return try Self.encode(request)
        case "get_rich_content_catalog":
            return try Self.encode(GSDRichContent.catalog())
        case "get_dashboard":
            let tasks = try await store.fetchAllTasks()
            let summary = GSDHanlinDashboard(tasks: tasks, now: Date())
            return try Self.encode(summary)
        case "list_tags":
            let tasks = try await store.fetchAllTasks()
            return try Self.encode(Array(Set(tasks.flatMap(\.tags))).sorted())
        case "list_smart_views":
            let views = await store.allViews
            return try Self.encode(views.map {
                ViewSummary(id: $0.id, name: $0.name, icon: $0.icon, builtIn: $0.isBuiltIn)
            })
        case "list_saved_tasks":
            return try Self.encode((try await store.fetchAllTasks()).filter(\.isSaved).map(TaskSummary.init))
        case "list_archived_tasks":
            return try Self.encode(await store.archivedTasks.map(TaskSummary.init))
        case "list_trashed_tasks":
            return try Self.encode(try await store.trashedTasks().map(ArchivedTaskSummary.init))
        case "create_task":
            guard let title = a.title else { throw HanlinHostError.invalidArguments }
            let now = Date()
            var task = GSDModel.Task(
                id: IDGenerator.generate(size: IDGenerator.Size.task),
                title: title, description: a.description ?? "",
                urgent: a.urgent ?? false, important: a.important ?? true,
                createdAt: now, updatedAt: now,
                dueDate: try Self.date(a.dueAt),
                tags: a.tags ?? [], estimatedMinutes: a.estimateMinutes)
            if let planned = a.plannedAt { task.plannedDate = try Self.plannedDate(planned) }
            task = try Self.applyingRichArguments(a, to: task)
            try requireLocalAdmission(localAdmission)
            try await store.create(task)
            return try Self.encode(task)
        case "update_task":
            guard let id = a.id, let original = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            var task = original
            if let title = a.title { task.title = title }
            if let description = a.description, description != task.description {
                task.description = description
                if a.richSource == nil { task.richContent = "" }
            }
            if let urgent = a.urgent { task.urgent = urgent }
            if let important = a.important { task.important = important }
            if a.clearDue == true { task.dueDate = nil }
            else if let due = a.dueAt { task.dueDate = try Self.date(due) }
            if a.clearPlanned == true { task.plannedDate = nil }
            else if let planned = a.plannedAt { task.plannedDate = try Self.plannedDate(planned) }
            if let tags = a.tags { task.tags = tags }
            if let estimate = a.estimateMinutes { task.estimatedMinutes = estimate }
            task = try Self.applyingRichArguments(a, to: task)
            try requireLocalAdmission(localAdmission)
            guard try await store.saveEdits(task, openedAs: original) else {
                throw HanlinHostError.staleContext
            }
            return try Self.encode(try await store.fetchTask(id: id))
        case "set_rich_content":
            guard let id = a.id, let original = try await store.fetchTask(id: id) else {
                throw HanlinHostError.invalidArguments
            }
            var edited = original
            if a.clear == true { edited.richContent = "" }
            else if let source = a.source, let plainText = a.plainText {
                edited = try GSDRichContent.replacing(task: original, source: source, plainText: plainText, resetState: a.resetState == true)
            } else { throw GSDRichContentError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            guard try await store.saveEdits(edited, openedAs: original) else { throw HanlinHostError.staleContext }
            return try Self.encode(try await store.fetchTask(id: id))
        case "set_completed":
            guard let id = a.id, let completed = a.completed,
                  let task = try await store.fetchTask(id: id) else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            if task.completed != completed { try await store.toggleComplete(task) }
            return try Self.encode(CompletionSummary(id: id, completed: completed))
        case "delete_task":
            guard let id = a.id, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.delete(task)
            return try Self.encode(["trashed": id])
        case "add_subtask":
            guard let id = a.id, let title = a.title, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.addSubtask(to: task, title: title)
            return try Self.encode(try await store.fetchTask(id: id))
        case "toggle_subtask":
            guard let id = a.id, let subtaskID = a.subtaskId, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.toggleSubtask(in: task, subtaskID: subtaskID)
            return try Self.encode(try await store.fetchTask(id: id))
        case "add_dependency":
            guard let id = a.id, let dependency = a.dependencyId, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.addDependency(dependency, to: task)
            return try Self.encode(try await store.fetchTask(id: id))
        case "remove_dependency":
            guard let id = a.id, let dependency = a.dependencyId, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.removeDependency(dependency, from: task)
            return try Self.encode(try await store.fetchTask(id: id))
        case "bulk_complete":
            try requireLocalAdmission(localAdmission)
            let outcome = try await store.bulkComplete(ids: Set(a.ids ?? []))
            return try Self.encode(BulkSummary(outcome))
        case "bulk_add_tags":
            try requireLocalAdmission(localAdmission)
            let outcome = try await store.bulkAddTags(ids: Set(a.ids ?? []), tags: a.tags ?? [])
            return try Self.encode(BulkSummary(outcome))
        case "bulk_move":
            guard let q = a.quadrant.flatMap(Self.quadrant) else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            let outcome = try await store.bulkMove(ids: Set(a.ids ?? []), to: q)
            return try Self.encode(BulkSummary(outcome))
        case "set_focus":
            guard let id = a.id else { throw HanlinHostError.invalidArguments }
            let date: String? = a.clear == true ? nil : a.date
            let rank: Int? = a.clear == true ? nil : a.rank
            guard a.clear == true || (date != nil && rank != nil) else {
                throw HanlinHostError.invalidArguments
            }
            try requireLocalAdmission(localAdmission)
            try await store.setFocus(id: id, date: date, rank: rank)
            return try Self.encode(try await store.fetchTask(id: id))
        case "start_timer":
            guard let id = a.id, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.startTimer(task)
            return try Self.encode(["timerStarted": id])
        case "stop_timer":
            guard let id = a.id, let task = try await store.fetchTask(id: id)
            else { throw HanlinHostError.invalidArguments }
            try requireLocalAdmission(localAdmission)
            try await store.stopTimer(task, notes: a.notes)
            return try Self.encode(["timerStopped": id])
        default: throw HanlinHostError.unknownTool
        }
    }

    private func validateRichState(_ args: GSDHanlinArguments, tool: String) async throws {
        guard ["create_task", "update_task", "set_rich_content"].contains(tool) else { return }
        let standalone = tool == "set_rich_content"
        guard let source = standalone ? args.source : args.richSource,
              let plainText = standalone ? args.plainText : args.richPlainText else { return }
        let fallback: String
        if tool == "create_task" {
            let document = try GSDRichContent.make(taskID: "new-task", source: source, plainText: plainText)
            fallback = GSDRichContent.fallback(document.plainText)
        } else {
            guard let id = args.id, let task = try await store.fetchTask(id: id) else { throw HanlinHostError.invalidArguments }
            let reset = (standalone ? args.resetState : args.richResetState) == true
            fallback = try GSDRichContent.replacing(task: task, source: source, plainText: plainText, resetState: reset).description
        }
        if let description = args.description, description != fallback { throw GSDRichContentError.invalidArguments }
    }

    private static func richStateSummary(_ args: GSDHanlinArguments, tool: String) -> String {
        guard tool == "set_rich_content" || args.richSource != nil || args.clearRichContent == true else { return "" }
        if (tool == "set_rich_content" ? args.clear : args.clearRichContent) == true {
            return String(localized: " · Remove rich content")
        }
        let reset = (tool == "set_rich_content" ? args.resetState : args.richResetState) == true
        return reset ? String(localized: " · Reset component values") : String(localized: " · Keep component values")
    }

    private static func validateRichArguments(_ args: GSDHanlinArguments, tool: String) throws {
        guard ["create_task", "update_task", "set_rich_content"].contains(tool) else { return }
        let standalone = tool == "set_rich_content"
        let source = standalone ? args.source : args.richSource
        let plainText = standalone ? args.plainText : args.richPlainText
        let clear = (standalone ? args.clear : args.clearRichContent) == true
        let reset = (standalone ? args.resetState : args.richResetState) == true
        if clear {
            guard source == nil && plainText == nil && !reset else { throw GSDRichContentError.invalidArguments }
            return
        }
        if !standalone && source == nil && plainText == nil && !reset { return }
        guard let source, let plainText else { throw GSDRichContentError.invalidArguments }
        let document = try GSDRichContent.make(taskID: args.id ?? "new-task", source: source, plainText: plainText)
        _ = try document.encodedJSON()
    }

    private static func applyingRichArguments(_ args: GSDHanlinArguments, to task: GSDModel.Task) throws -> GSDModel.Task {
        if args.clearRichContent == true { var cleared = task; cleared.richContent = ""; return cleared }
        guard let source = args.richSource, let plainText = args.richPlainText else { return task }
        let result = try GSDRichContent.replacing(task: task, source: source, plainText: plainText, resetState: args.richResetState == true)
        if let description = args.description, description != result.description { throw GSDRichContentError.invalidArguments }
        return result
    }

    private static func quadrant(_ value: String) -> Quadrant? {
        switch value {
        case "do_first": .urgentImportant
        case "schedule": .notUrgentImportant
        case "delegate": .urgentNotImportant
        case "eliminate": .notUrgentNotImportant
        default: nil
        }
    }

    private static func validatePlanningArguments(_ args: GSDHanlinArguments, tool: String) throws {
        guard tool == "create_task" || tool == "update_task" else { return }
        guard !(args.clearPlanned == true && args.plannedAt != nil) else {
            throw HanlinHostError.invalidArguments
        }
        if let raw = args.plannedAt { _ = try plannedDate(raw) }
    }

    /// Planning uses the original TaskExport storage codec. Civil components are checked
    /// before Foundation parsing, which otherwise normalizes impossible dates silently.
    private static func plannedDate(_ raw: String) throws -> Date {
        let pattern = #"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,9})?(?:Z|[+-][0-9]{2}:[0-9]{2})$"#
        guard let match = raw.range(of: pattern, options: .regularExpression),
              match == raw.startIndex..<raw.endIndex else {
            throw HanlinHostError.invalidArguments
        }
        let bytes = Array(raw.utf8)
        func number(_ range: Range<Int>) -> Int {
            range.reduce(0) { $0 * 10 + Int(bytes[$1] - 48) }
        }
        let year = number(0..<4), month = number(5..<7), day = number(8..<10)
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...12).contains(month), (1...days[month - 1]).contains(day),
              number(11..<13) < 24, number(14..<16) < 60, number(17..<19) < 60 else {
            throw HanlinHostError.invalidArguments
        }
        if bytes.last != 90 {
            let start = bytes.count - 6
            guard number((start + 1)..<(start + 3)) < 24,
                  number((start + 4)..<(start + 6)) < 60 else {
                throw HanlinHostError.invalidArguments
            }
        }
        guard let value = try date(raw), TaskExport.isRepresentablePlannedDate(value) else {
            throw HanlinHostError.invalidArguments
        }
        return value
    }

    private static func date(_ raw: String?) throws -> Date? {
        guard let raw else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let value = iso.date(from: raw) { return value }
        iso.formatOptions = [.withInternetDateTime]
        if let value = iso.date(from: raw) { return value }
        iso.formatOptions = [.withFullDate]
        if let value = iso.date(from: raw) { return value }
        throw HanlinHostError.invalidArguments
    }

    private static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            // Keep existing tool fields byte-compatible while exposing the original
            // millisecond planning value without the old .iso8601 truncation.
            formatter.formatOptions = encoder.codingPath.last?.stringValue == "plannedDate"
                ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        let data = try encoder.encode(value)
        guard data.count <= 1_048_576, let text = String(data: data, encoding: .utf8) else {
            throw HanlinHostError.outputLimitExceeded
        }
        return text
    }

    private struct TaskSummary: Encodable {
        let task: GSDModel.Task
        init(_ task: GSDModel.Task) { self.task = task }
        private enum Keys: String, CodingKey { case hasRichContent }
        func encode(to encoder: Encoder) throws {
            var summary = task; summary.richContent = nil
            try summary.encode(to: encoder)
            var fields = encoder.container(keyedBy: Keys.self)
            try fields.encode(task.richContent?.isEmpty == false, forKey: .hasRichContent)
        }
    }

    private struct ArchivedTaskSummary: Encodable {
        let record: ArchivedTask
        init(_ record: ArchivedTask) { self.record = record }
        private enum Keys: String, CodingKey { case hasRichContent }
        func encode(to encoder: Encoder) throws {
            var summary = record; summary.task.richContent = nil
            try summary.encode(to: encoder)
            var fields = encoder.container(keyedBy: Keys.self)
            try fields.encode(record.task.richContent?.isEmpty == false, forKey: .hasRichContent)
        }
    }

    private struct CompletionSummary: Encodable { let id: String; let completed: Bool }
    private struct ViewSummary: Encodable {
        let id: String
        let name: String
        let icon: String
        let builtIn: Bool
    }
    private struct BulkSummary: Encodable {
        let completedIDs: [String]
        let failures: [Failure]
        struct Failure: Encodable { let taskID: String; let message: String }
        init(_ outcome: BulkActionResult) {
            completedIDs = outcome.completedIDs.sorted()
            failures = outcome.failures.map { .init(taskID: $0.taskID, message: $0.message) }
        }
    }
}
