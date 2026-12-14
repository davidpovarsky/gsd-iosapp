import Foundation
import GSDStore
#if DEBUG && canImport(Darwin)
import Darwin
#endif

/// Diagnostic-only branch. Reads identifiers and presentation lifetime under the
/// existing isolated rich-content launch flag; it never changes routing or input.
enum EditorRoutingDiagnostic {
    static func record(_ event: String, sceneID: String? = nil,
                       routeID: UUID? = nil, editorID: String? = nil,
                       state: String? = nil, count: Int? = nil,
                       allowed: Bool? = nil, hasTitle: Bool? = nil,
                       deduplicate: Bool = false) {
        #if DEBUG && canImport(Darwin)
        guard shouldRecord else { return }
        writer.record(event, sceneID: sceneID, routeID: routeID, editorID: editorID,
                      state: state, count: count, allowed: allowed, hasTitle: hasTitle,
                      deduplicate: deduplicate)
        #endif
    }

    static func requestState(_ request: EditorRequest?) -> String {
        switch request {
        case .none: "none"
        case .some(.new): "new"
        case .some(.edit): "edit"
        }
    }

    #if DEBUG && canImport(Darwin)
    private static var shouldRecord: Bool {
        if HarnessLaunch.isIsolated,
           ProcessInfo.processInfo.arguments.contains("--demo-rich-input-observation") { return true }
        #if targetEnvironment(simulator)
        // Calendar acceptance deliberately uses its ordinary file-backed guest store.
        // Do not add a --demo flag: that would select a different database contract.
        let environment = ProcessInfo.processInfo.environment
        guard environment["GSD_WORKSPACE_EDITOR_DIAGNOSTIC"] == "1",
              environment["GSD_SYSTEM_SURFACE_FRESH_SIMULATOR"] == "1",
              let expected = environment["GSD_SYSTEM_SURFACE_SIMULATOR_UDID"].flatMap(UUID.init(uuidString:)),
              let actual = environment["SIMULATOR_UDID"].flatMap(UUID.init(uuidString:)),
              expected == actual else { return false }
        return true
        #else
        return false
        #endif
    }

    private static let writer = Writer()

    private final class Writer: @unchecked Sendable {
        private let lock = NSLock()
        private let queue = DispatchQueue(label: "com.itorah.gsd.editor-routing-diagnostic")
        private var sequence = 0
        private var lastStates: [String: String] = [:]

        func record(_ event: String, sceneID: String?, routeID: UUID?, editorID: String?,
                    state: String?, count: Int?, allowed: Bool?, hasTitle: Bool?,
                    deduplicate: Bool) {
            lock.lock()
            defer { lock.unlock() }
            guard sequence < 96 else { return }
            if deduplicate {
                let key = [String(event.prefix(80)), String((sceneID ?? "").prefix(128)),
                           routeID?.uuidString ?? "", String((editorID ?? "").prefix(128))]
                    .joined(separator: "|")
                let value = [String(describing: state), String(describing: count),
                             String(describing: allowed), String(describing: hasTitle)]
                    .joined(separator: "|")
                guard lastStates[key] != value else { return }
                lastStates[key] = value
            }
            sequence += 1
            var entry: [String: Any] = [
                "schema": "gsd-editor-routing-diagnostic-v1",
                "event": String(event.prefix(80)),
                "sequence": sequence,
                "pid": ProcessInfo.processInfo.processIdentifier,
                "unixTime": Date().timeIntervalSince1970,
                "uptime": ProcessInfo.processInfo.systemUptime
            ]
            if let sceneID { entry["sceneID"] = String(sceneID.prefix(128)) }
            if let routeID { entry["routeID"] = routeID.uuidString }
            if let editorID { entry["editorID"] = String(editorID.prefix(128)) }
            if let state { entry["state"] = String(state.prefix(80)) }
            if let count { entry["pendingCount"] = count }
            if let allowed { entry["allowed"] = allowed }
            if let hasTitle { entry["hasTitle"] = hasTitle }
            guard var data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]),
                  data.count < 2048 else { return }
            data.append(10)
            let line = data
            queue.async { Self.append(line) }
        }

        private static func append(_ data: Data) {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("gsd-editor-routing-diagnostic-v1", isDirectory: true)
            do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
            catch { return }
            var directoryInfo = stat()
            guard lstat(directory.path, &directoryInfo) == 0,
                  directoryInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { return }
            let file = directory.appendingPathComponent(
                "trace-\(ProcessInfo.processInfo.processIdentifier).jsonl")
            let descriptor = open(file.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, mode_t(0o600))
            guard descriptor >= 0 else { return }
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0,
                  info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                  info.st_size >= 0, info.st_size + off_t(data.count) <= 192 * 1024 else { return }
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var sent = 0
                while sent < raw.count {
                    let count = Darwin.write(descriptor, base.advanced(by: sent), raw.count - sent)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { return }
                    sent += count
                }
                _ = fsync(descriptor)
            }
        }
    }
    #endif
}
