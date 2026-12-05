#if DEBUG && canImport(UIKit)
import Foundation
import UIKit

/// Temporary diagnostic: public, read-only UIKit input routing. No model operations.
@MainActor enum GSDWindowInputProbe {
    private static var started = false
    static func start() {
        guard !started else { return }
        started = true
        _Concurrency.Task { @MainActor in
            for _ in 0..<180 {
                try? await _Concurrency.Task.sleep(for: .milliseconds(500))
                sample()
            }
        }
    }
    private static func sample() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }.flatMap(\.windows)
        var count = 0
        var switches: [UISwitch] = []
        func walk(_ view: UIView, depth: Int) {
            guard depth < 25, count < 4096 else { return }
            count += 1
            if let control = view as? UISwitch { switches.append(control) }
            for child in view.subviews { walk(child, depth: depth + 1) }
        }
        for window in windows { walk(window, depth: 0) }
        guard !switches.isEmpty else { return }
        func info(_ view: UIView) -> [String: Any] {
            ["class": String(describing: type(of: view)), "frame": String(describing: view.frame),
             "bounds": String(describing: view.bounds), "hidden": view.isHidden, "alpha": Double(view.alpha),
             "interaction": view.isUserInteractionEnabled, "clips": view.clipsToBounds,
             "screenFrame": String(describing: view.convert(view.bounds, to: nil)),
             "presentationFrame": view.layer.presentation().map { String(describing: $0.frame) } ?? "<none>"]
        }
        let controls: [[String: Any]] = switches.map { control in
            let center = control.convert(CGPoint(x: control.bounds.midX, y: control.bounds.midY), to: nil)
            var ancestry: [[String: Any]] = []
            var ancestor: UIView? = control
            while let view = ancestor, ancestry.count < 18 {
                var item = info(view)
                item["containsCenter"] = view.point(inside: view.convert(center, from: nil), with: nil)
                ancestry.append(item)
                ancestor = view.superview
            }
            let hits: [[String: Any]] = windows.prefix(8).map { window in
                var chain: [[String: Any]] = []
                var hit = window.hitTest(window.convert(center, from: nil), with: nil)
                while let view = hit, chain.count < 18 {
                    chain.append(info(view))
                    hit = view.superview
                }
                return ["window": String(describing: type(of: window)), "key": window.isKeyWindow,
                        "level": window.windowLevel.rawValue, "hitAncestors": chain]
            }
            return ["control": info(control), "isOn": control.isOn, "enabled": control.isEnabled,
                    "center": ["x": center.x, "y": center.y], "ancestors": ancestry, "hits": hits,
                    "targets": control.allTargets.map { target in
                        ["class": String(describing: type(of: target)),
                         "valueChanged": control.actions(forTarget: target, forControlEvent: .valueChanged) ?? []] as [String: Any]
                    }]
        }
        let value: [String: Any] = ["at": Date().timeIntervalSince1970,
            "pid": ProcessInfo.processInfo.processIdentifier, "scope": "read_only_compiled_native_hit_probe",
            "sqlWrites": 0, "viewCount": count, "switches": controls]
        do {
            let root = URL(fileURLWithPath: "/Users/m1/builds/gsd-calendar-next-a81ecac4/compiled-probe-v1", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let file = root.appendingPathComponent("probe-\(ProcessInfo.processInfo.processIdentifier).jsonl")
            var data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            data.append(0x0a)
            if FileManager.default.fileExists(atPath: file.path) {
                let handle = try FileHandle(forWritingTo: file)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } else { try data.write(to: file, options: .atomic) }
        } catch {
            NSLog("Native input probe could not save view metadata: %@", String(describing: error))
        }
    }
}
#endif
