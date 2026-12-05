#if GSD_WORKSPACE_MUTATION_BASELINE
import GSDStore
import GSDHanlinAgent

/// Test-only compatibility for unchanged 3b5 production: the old adapter had no admission
/// argument and non-Hanlin workspace callbacks had no captured presentation action lease.
/// This lets the same behavioral tests compile on baseline; it never implements a mutation.
extension GSDTaskWorkspaceMutations {
    public init(store: TaskStore, isActive: @escaping @MainActor () -> Bool) {
        self.init(store: store)
    }
}

extension GSDTaskWorkspacePresentationSession {
    var actionAdmission: @MainActor () -> Bool { { true } }
}
#endif
