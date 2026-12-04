import SwiftUI

#if DEBUG && canImport(UIKit)
import Darwin
import Foundation
import GSDStore
import QuartzCore
import UIKit

/// A finite, opt-in observation of existing UI state. It never changes input or animations.
@MainActor
enum RichInputObservation {
    static let argument = "--demo-rich-input-observation"
    private static let enabled = HarnessLaunch.isIsolated
        && ProcessInfo.processInfo.arguments.contains(argument)
    static var isEnabled: Bool { enabled }
    private static weak var anchor: UIView?
    private static weak var window: UIWindow?
    private static var observer: InputObserver?
    private static var armed = false
    private static var ended = false
    private static var samples = 0
    private static var cumulativeScanSeconds: TimeInterval = 0
    private static var queueDrops = 0
    private static var fields: [Int: FieldEvents] = [:]
    private static var keyboardWill = false
    private static var keyboardDid = false
    private static var delayed: [DispatchWorkItem] = []
    private static let writer = TraceWriter()

    private final class ObjectToken {
        weak var object: AnyObject?
        let value: Int
        init(_ object: AnyObject, _ value: Int) { self.object = object; self.value = value }
    }
    private static var tokens: [ObjectIdentifier: ObjectToken] = [:]
    private static var nextToken = 1
    private static var identityTruncated = false
    private struct FieldEvents {
        let ordinal: Int
        var began = false
        var changed = false
        var ended = false
    }

    static func attach(_ view: UIView) {
        guard enabled, !ended, let actual = view.window else { return }
        anchor = view
        window = actual
    }

    static func armAfterSuccessfulLocalStateCommit() {
        guard enabled, !armed, !ended, let window, anchor?.window === window else { return }
        armed = true
        observer = InputObserver()
        sample("local-state-commit-returned", field: nil, ordinal: nil)
    }

    static func editorDisappeared() {
        guard enabled, armed, !ended else { return }
        sample("editor-disappeared", field: nil, ordinal: nil)
        stop()
    }

    private static func stop() {
        ended = true
        observer?.stop()
        observer = nil
        for work in delayed { work.cancel() }
        delayed.removeAll()
    }

    @MainActor private final class InputObserver: NSObject {
        override init() {
            super.init()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(began(_:)), name: UITextField.textDidBeginEditingNotification, object: nil)
            center.addObserver(self, selector: #selector(changed(_:)), name: UITextField.textDidChangeNotification, object: nil)
            center.addObserver(self, selector: #selector(ended(_:)), name: UITextField.textDidEndEditingNotification, object: nil)
            center.addObserver(self, selector: #selector(willChange(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
            center.addObserver(self, selector: #selector(didChange(_:)), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        }
        @objc private func began(_ note: Notification) { RichInputObservation.fieldEvent(note, phase: "begin") }
        @objc private func changed(_ note: Notification) { RichInputObservation.fieldEvent(note, phase: "first-change") }
        @objc private func ended(_ note: Notification) { RichInputObservation.fieldEvent(note, phase: "end") }
        @objc private func willChange(_ note: Notification) { RichInputObservation.keyboardEvent(note, will: true) }
        @objc private func didChange(_ note: Notification) { RichInputObservation.keyboardEvent(note, will: false) }
        func stop() { NotificationCenter.default.removeObserver(self) }
    }

    private static func presentedChain(_ window: UIWindow, deadline: TimeInterval? = nil) -> [UIViewController] {
        var chain: [UIViewController] = []
        var current = window.rootViewController
        while let controller = current, chain.count < 12 {
            if let deadline, ProcessInfo.processInfo.systemUptime >= deadline { break }
            chain.append(controller)
            current = controller.presentedViewController
        }
        return chain
    }

    private static func scoped(_ field: UITextField) -> Bool {
        guard armed, !ended, let window, anchor?.window === window, field.window === window,
              window.windowScene?.activationState == .foregroundActive,
              let presented = presentedChain(window).last?.viewIfLoaded else { return false }
        return field.isDescendant(of: presented)
    }

    private static func fieldEvent(_ note: Notification, phase: String) {
        guard let field = note.object as? UITextField, scoped(field) else { return }
        let key = token(field)
        guard key != 0 else { return }
        if fields[key] == nil {
            guard fields.count < 3 else { return }
            fields[key] = FieldEvents(ordinal: fields.count + 1)
        }
        guard var events = fields[key] else { return }
        switch phase {
        case "begin": guard !events.began else { return }; events.began = true
        case "first-change": guard !events.changed else { return }; events.changed = true
        case "end": guard !events.ended else { return }; events.ended = true
        default: return
        }
        fields[key] = events
        sample("field-" + phase, field: field, ordinal: events.ordinal)
        if phase == "first-change", delayed.count < 3, !ended {
            let ordinal = events.ordinal
            let requested = ProcessInfo.processInfo.systemUptime + 3
            let work = DispatchWorkItem { [weak field] in
                MainActor.assumeIsolated {
                    guard let field, RichInputObservation.scoped(field) else { return }
                    RichInputObservation.sample("field-first-change-plus-three-seconds", field: field,
                        ordinal: ordinal, extra: ["requestedUptime": requested,
                            "actualDelaySeconds": ProcessInfo.processInfo.systemUptime - (requested - 3)])
                }
            }
            delayed.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        }
    }

    private static func keyboardEvent(_ note: Notification, will: Bool) {
        guard armed, !ended, let window, anchor?.window === window, window.isKeyWindow,
              window.windowScene?.activationState == .foregroundActive else { return }
        if will {
            guard !keyboardWill else { return }; keyboardWill = true
        } else {
            guard keyboardWill, !keyboardDid else { return }; keyboardDid = true
        }
        var details: [String: Any] = ["keyboardScope": "notification while the anchor app window is key; owner is not independently identified"]
        if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue {
            details["keyboardEndFrameInScreenCoordinates"] = rect(frame.cgRectValue)
        }
        if let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber {
            details["keyboardAnimationDuration"] = number(duration.doubleValue)
        }
        sample(will ? "keyboard-will-change" : "keyboard-did-change", field: nil, ordinal: nil, extra: details)
    }

    private static func token(_ object: AnyObject?) -> Int {
        guard let object else { return 0 }
        let key = ObjectIdentifier(object)
        if let old = tokens[key], old.object === object { return old.value }
        guard tokens.count < 4096 else { identityTruncated = true; return 0 }
        let result = nextToken; nextToken += 1
        tokens[key] = ObjectToken(object, result)
        return result
    }
    private static func name(_ object: AnyObject) -> String { String(String(describing: type(of: object)).prefix(80)) }
    private static func number(_ value: Double) -> Any {
        if value.isFinite { return value }
        if value.isNaN { return "NaN" }
        return value.sign == .minus ? "-Infinity" : "+Infinity"
    }
    private static func rect(_ value: CGRect) -> [Any] {
        [number(Double(value.minX)), number(Double(value.minY)), number(Double(value.width)), number(Double(value.height))]
    }
    private static func viewRecord(_ view: UIView) -> [String: Any] {
        var row: [String: Any] = ["token": token(view), "class": name(view), "parent": token(view.superview),
            "window": token(view.window), "firstResponder": view.isFirstResponder,
            "hidden": view.isHidden, "alpha": number(Double(view.alpha)), "frame": rect(view.frame)]
        if let id = view.accessibilityIdentifier,
           id.hasPrefix("hanlin-rich-") || id.hasPrefix("task-rich-") || id.hasPrefix("openui-native-") || id.hasPrefix("hanlin-openui-") {
            row["optionalAccessibilityIdentifier"] = String(id.prefix(128))
        }
        if let field = view as? UITextField { row["isEditing"] = field.isEditing }
        if let spinner = view as? UIActivityIndicatorView { row["isAnimating"] = spinner.isAnimating }
        return row
    }

    private static func viewAncestry(_ view: UIView, deadline: TimeInterval, visited: inout Int) -> [String: Any] {
        var rows: [[String: Any]] = []
        var parent = view.superview
        while let current = parent, rows.count < 16, visited < 512,
              ProcessInfo.processInfo.systemUptime < deadline {
            visited += 1
            rows.append(viewRecord(current))
            parent = current.superview
        }
        return ["rows": rows, "completeToWindowRoot": parent == nil,
                "partialByTimeNodeOrAncestryCap": parent != nil,
                "maximumRows": 16, "usesSharedViewVisitBudget": true]
    }

    private static func animationRecord(_ animation: CAAnimation, layer: CALayer, key: String, depth: Int) -> [String: Any] {
        var row: [String: Any] = ["layer": token(layer), "class": name(animation), "key": String(key.prefix(128)),
            "groupDepth": depth, "duration": number(animation.duration), "beginTime": number(animation.beginTime),
            "timeOffset": number(animation.timeOffset), "speed": number(Double(animation.speed)),
            "repeatCount": number(Double(animation.repeatCount)), "repeatDuration": number(animation.repeatDuration),
            "autoreverses": animation.autoreverses, "removedOnCompletion": animation.isRemovedOnCompletion,
            "fillMode": animation.fillMode.rawValue]
        if let property = animation as? CAPropertyAnimation { row["keyPath"] = property.keyPath.map { String($0.prefix(128)) } ?? "<none>" }
        return row
    }

    private static func sample(_ event: String, field: UITextField?, ordinal: Int?, extra: [String: Any] = [:]) {
        guard armed, !ended, samples < 16, cumulativeScanSeconds < 0.128,
              let window, anchor?.window === window else { return }
        samples += 1
        guard writer.canAccept else { queueDrops += 1; if samples == 16 { stop() }; return }
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 0.008
        var viewStack: [UIView] = [window]
        var ownerViews: [ObjectIdentifier: UIView] = [:]
        var firstResponders: [[String: Any]] = []
        var activeIndicators: [[String: Any]] = []
        var views = 0
        var fieldDetails: [String: Any]?
        if let field, ProcessInfo.processInfo.systemUptime < deadline {
            views += 1
            var row = viewRecord(field)
            row["superviewAncestry"] = viewAncestry(field, deadline: deadline, visited: &views)
            fieldDetails = row
        }
        var skippedViewChildren = 0
        while let view = viewStack.popLast(), views < 512, ProcessInfo.processInfo.systemUptime < deadline {
            views += 1
            ownerViews[ObjectIdentifier(view.layer)] = view
            if view.isFirstResponder, firstResponders.count < 8 {
                var row = viewRecord(view)
                row["superviewAncestry"] = viewAncestry(view, deadline: deadline, visited: &views)
                firstResponders.append(row)
            }
            if let indicator = view as? UIActivityIndicatorView, indicator.isAnimating, activeIndicators.count < 8 {
                activeIndicators.append(viewRecord(indicator))
            }
            let children = view.subviews
            let remaining = max(0, 512 - views - viewStack.count)
            viewStack.append(contentsOf: children.prefix(remaining))
            skippedViewChildren += max(0, children.count - remaining)
        }
        let viewScanIncomplete = !viewStack.isEmpty || views >= 512 || skippedViewChildren > 0
            || ProcessInfo.processInfo.systemUptime >= deadline
        var layerStack: [CALayer] = [window.layer]
        var layers = 0
        var skippedLayerChildren = 0
        var skippedKeys = 0
        var skippedAnimationChildren = 0
        var animations: [[String: Any]] = []
        var animatedLayers: [[String: Any]] = []
        while let layer = layerStack.popLast(), layers < 1024, ProcessInfo.processInfo.systemUptime < deadline {
            layers += 1
            let keys = layer.animationKeys() ?? []
            skippedKeys += max(0, keys.count - 8)
            if !keys.isEmpty, animatedLayers.count < 64 {
                var row: [String: Any] = ["token": token(layer), "class": name(layer), "parent": token(layer.superlayer),
                    "hidden": layer.isHidden, "opacity": number(Double(layer.opacity)), "bounds": rect(layer.bounds),
                    "position": [number(Double(layer.position.x)), number(Double(layer.position.y))], "keyCount": keys.count]
                if let owner = ownerViews[ObjectIdentifier(layer)] {
                    row["ownerView"] = viewRecord(owner)
                    row["ownerViewAncestry"] = viewAncestry(owner, deadline: deadline, visited: &views)
                }
                if let presentation = layer.presentation() {
                    row["presentation"] = ["opacity": number(Double(presentation.opacity)), "bounds": rect(presentation.bounds),
                        "position": [number(Double(presentation.position.x)), number(Double(presentation.position.y))]]
                }
                animatedLayers.append(row)
            }
            for key in keys.prefix(8) {
                guard animations.count < 64, ProcessInfo.processInfo.systemUptime < deadline else { break }
                guard let animation = layer.animation(forKey: key) else { continue }
                var pending: [(CAAnimation, Int)] = [(animation, 0)]
                while let (item, depth) = pending.popLast(), animations.count < 64, ProcessInfo.processInfo.systemUptime < deadline {
                    animations.append(animationRecord(item, layer: layer, key: key, depth: depth))
                    if let group = item as? CAAnimationGroup, let children = group.animations {
                        if depth < 2 {
                            pending.append(contentsOf: children.prefix(8).map { ($0, depth + 1) })
                            skippedAnimationChildren += max(0, children.count - 8)
                        } else { skippedAnimationChildren += children.count }
                    }
                }
                skippedAnimationChildren += pending.count
            }
            let children = layer.sublayers ?? []
            let remaining = max(0, 1024 - layers - layerStack.count)
            layerStack.append(contentsOf: children.prefix(remaining))
            skippedLayerChildren += max(0, children.count - remaining)
        }
        let chain = presentedChain(window, deadline: deadline)
        var controllerRows: [[String: Any]] = []
        for controller in chain {
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
            controllerRows.append(["token": token(controller), "class": name(controller),
                "view": token(controller.viewIfLoaded), "beingPresented": controller.isBeingPresented,
                "beingDismissed": controller.isBeingDismissed])
        }
        var record: [String: Any] = ["schema": "gsd-rich-input-public-observation-v1", "event": event,
            "pid": ProcessInfo.processInfo.processIdentifier, "sample": samples, "uptime": start,
            "unixTime": Date().timeIntervalSince1970, "window": token(window), "anchor": token(anchor),
            "viewsVisited": views, "layersVisited": layers, "viewStackRemaining": viewStack.count,
            "viewScanIncomplete": viewScanIncomplete, "layerRowsAtCap": layers == 1024,
            "animationRowsAtCap": animations.count == 64, "scanDeadlineReached": ProcessInfo.processInfo.systemUptime >= deadline,
            "layerStackRemaining": layerStack.count, "skippedViewChildren": skippedViewChildren,
            "skippedLayerChildren": skippedLayerChildren, "skippedKeys": skippedKeys,
            "skippedAnimationChildren": skippedAnimationChildren, "identityCapacityReached": identityTruncated,
            "collectionElapsedSeconds": ProcessInfo.processInfo.systemUptime - start,
            "cooperativeScanTargetSeconds": 0.008, "frameworkCallsAreNotPreemptible": true,
            "firstResponders": firstResponders, "activeIndicators": activeIndicators,
            "animatedLayers": animatedLayers, "animations": animations, "priorQueueDrops": queueDrops,
            "presentedControllerChain": controllerRows,
            "controllerChainAtCap": chain.count == 12,
            "controllerChainMayBePartialByDeadline": ProcessInfo.processInfo.systemUptime >= deadline,
            "partialObservation": true,
            "animationAttachmentDoesNotProveXCTestOwnership": true]
        if let fieldDetails { record["eventField"] = fieldDetails }
        if let ordinal { record["fieldOrdinal"] = ordinal }
        for (key, value) in extra { record[key] = value }
        let scanElapsed = ProcessInfo.processInfo.systemUptime - start
        cumulativeScanSeconds += scanElapsed
        record["collectionElapsedSeconds"] = scanElapsed
        record["cumulativeObservedScanSeconds"] = cumulativeScanSeconds
        record["cumulativeScanDisableThresholdSeconds"] = 0.128
        record["laterScansDisabledByCumulativeTime"] = cumulativeScanSeconds >= 0.128
        record["scanTimingExcludesJSONEncodingAndQueuedFileIO"] = true
        var droppedRows = 0
        while let encoded = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) {
            if encoded.count + 1 <= 16 * 1024 {
                var line = encoded; line.append(10)
                if !writer.enqueue(line) { queueDrops += 1 }
                break
            }
            if !animations.isEmpty { animations.removeLast(); record["animations"] = animations }
            else if !animatedLayers.isEmpty { animatedLayers.removeLast(); record["animatedLayers"] = animatedLayers }
            else { queueDrops += 1; break }
            droppedRows += 1; record["rowsRemovedToMeetRecordCap"] = droppedRows
        }
        if samples == 16 || cumulativeScanSeconds >= 0.128 { stop() }
    }
}

private final class TraceWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.itorah.gsd.rich-input-observation", qos: .utility)
    private var pending = 0
    private var exhausted = false
    var canAccept: Bool {
        lock.lock(); defer { lock.unlock() }
        return !exhausted && pending < 2
    }
    func enqueue(_ data: Data) -> Bool {
        guard data.count <= 16 * 1024 else { return false }
        lock.lock()
        guard !exhausted, pending < 2 else { lock.unlock(); return false }
        pending += 1; lock.unlock()
        queue.async { [self] in
            let success = append(data)
            lock.lock(); pending -= 1; if !success { exhausted = true }; lock.unlock()
        }
        return true
    }
    private func append(_ data: Data) -> Bool {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("gsd-hanlin-idle-observation-v1", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { return false }
        var directoryInfo = stat()
        guard lstat(directory.path, &directoryInfo) == 0,
              directoryInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { return false }
        let file = directory.appendingPathComponent("trace.jsonl")
        let fd = open(file.path, O_RDWR | O_CREAT | O_APPEND | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { return false }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
        defer { flock(fd, LOCK_UN) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_size >= 0, info.st_size <= 256 * 1024 else { return false }
        var output = Data()
        if info.st_size > 0 {
            var last: UInt8 = 0
            guard pread(fd, &last, 1, info.st_size - 1) == 1 else { return false }
            if last != 10 { output.append(10) } // Preserve any earlier partial line, then delimit the new record.
        }
        output.append(data)
        guard info.st_size + off_t(output.count) <= 256 * 1024 else { return false }
        return output.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            var sent = 0
            while sent < raw.count {
                let count = Darwin.write(fd, base.advanced(by: sent), raw.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return fsync(fd) == 0
        }
    }
}

@MainActor
private struct RichInputObservationAnchor: UIViewRepresentable {
    final class AnchorView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            RichInputObservation.attach(self)
        }
    }
    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }
    func updateUIView(_ view: AnchorView, context: Context) { RichInputObservation.attach(view) }
}
#endif

extension View {
    @MainActor
    @ViewBuilder
    func richInputObservationHost() -> some View {
        #if DEBUG && canImport(UIKit)
        if RichInputObservation.isEnabled {
            self.background {
                RichInputObservationAnchor().frame(width: 0, height: 0)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .onDisappear { RichInputObservation.editorDisappeared() }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
