#if GSD_HANLIN_ADMISSION_FIXTURE
import GSDSync

/// Compile-only dependency: the exact SessionStore receives coordinator:nil in this fixture.
/// A call traps; no sync execution or replacement task engine is represented here.
@MainActor
final class SyncCoordinator {
    func beginSignIn(previousOwner: String?) async { fatalError("Unexpected fixture coordinator") }
    func cancelSignIn() { fatalError("Unexpected fixture coordinator") }
    func start(trigger: SyncTrigger) { fatalError("Unexpected fixture coordinator") }
    func signedOut() { fatalError("Unexpected fixture coordinator") }
    func holdForAccountDeletion() { fatalError("Unexpected fixture coordinator") }
    func releaseAfterFailedAccountDeletion() { fatalError("Unexpected fixture coordinator") }
    func eraseRemoteTasksPass() async -> AccountDeleter.ErasePass { fatalError("Unexpected fixture coordinator") }
    func syncNow() async { fatalError("Unexpected fixture coordinator") }
    func withExternalWritesPaused<T>(_ operation: @MainActor () async throws -> T) async throws -> T {
        fatalError("Unexpected fixture coordinator")
    }
}
#endif
