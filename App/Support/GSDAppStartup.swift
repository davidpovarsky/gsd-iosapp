import Foundation
import SwiftUI

/// App-owned lifetime. A window's .task may await this task, but cancelling that
/// waiter (including closing the first window) does not cancel shared startup.
@MainActor
final class GSDAppStartup {
    private var task: _Concurrency.Task<Void, Never>?
    private var tokenObserver: NSObjectProtocol?
    private var phase: ScenePhase?
    private var launch: (@MainActor () -> Void)?
    private(set) var isComplete = false
    private(set) var hasLaunched = false

    func runOnce(initialPhase: ScenePhase,
                 operation: @escaping @MainActor () async -> Void,
                 launch: @escaping @MainActor () -> Void) async {
        if task == nil {
            if phase == nil { phase = initialPhase }
            self.launch = launch
            task = _Concurrency.Task {
                await operation()
                isComplete = true
                startLaunchIfReady()
            }
        }
        await task?.value
    }

    @discardableResult
    func updatePhase(_ phase: ScenePhase) -> Bool {
        let changed = self.phase != phase
        self.phase = phase
        return changed
    }

    /// A launch that finishes in the background remains pending until the actual
    /// aggregate active transition, after the app resumes its database/session.
    @discardableResult
    func startLaunchIfReady() -> Bool {
        guard isComplete, phase == .active, !hasLaunched, let launch else { return false }
        hasLaunched = true
        launch()
        return true
    }

    func observeTokenChangesOnce(_ action: @escaping @MainActor @Sendable () async -> Void) {
        guard tokenObserver == nil else { return }
        tokenObserver = NotificationCenter.default.addObserver(
            forName: KeychainTokenStore.didChangeNotification, object: nil, queue: .main
        ) { _ in
            _Concurrency.Task { @MainActor in await action() }
        }
    }
}
