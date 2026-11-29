import HanlinPresentationKit

/// Task-owned history restores both authored parts and original interactive state.
public struct GSDRichDocumentHistory {
    public private(set) var document: HanlinRichDocument
    private var previous: [HanlinRichDocument] = []
    private var following: [HanlinRichDocument] = []
    public init(document: HanlinRichDocument) { self.document = document }
    public var canUndo: Bool { !previous.isEmpty }
    public var canRedo: Bool { !following.isEmpty }
    public mutating func apply(_ next: HanlinRichDocument) {
        guard next != document else { return }
        previous.append(document); following.removeAll(); document = next
    }
    public mutating func undo() {
        guard let prior = previous.popLast() else { return }
        following.append(document); document = prior
    }
    public mutating func redo() {
        guard let next = following.popLast() else { return }
        previous.append(document); document = next
    }
}
