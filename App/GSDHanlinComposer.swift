import SwiftUI
import UIKit
import HanlinChatUI
import HanlinPresentationKit

/// Host adapter only: the original SDK owns Morph material, editor, motion and layout.
@MainActor
struct GSDHanlinComposer: View {
    let draft: HanlinComposerDraft
    let availableHeight: CGFloat
    let modelName: String
    let isRunning: Bool
    let canSend: Bool
    let openModel: () -> Void
    let openMCP: () -> Void
    let send: () -> Void
    let stop: () -> Void
    @State private var expanded = false
    @State private var page: String?
    @State private var editorHeight: CGFloat = HanlinMorphStyle.editorMinimumHeight
    @State private var toolbarHeight: CGFloat = 44
    @State private var editorHandle = EditorHandle()

    private var layout: HanlinMorphGeometry.Layout {
        HanlinMorphGeometry.layout(availableHeight: availableHeight,
            accessoryNaturalHeight: 0, capabilitiesHeight: 0,
            naturalEditorHeight: editorHeight, toolbarHeight: toolbarHeight,
            isPanelExpanded: expanded, isEditorExpanded: false)
    }
    private var text: Binding<String> {
        Binding(get: { draft.text }, set: { draft.text = $0 })
    }
    private var maySend: Bool {
        canSend && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HanlinMorphComposer(isExpanded: $expanded, activePage: $page,
            availableHeight: availableHeight, accessoryHeight: 0,
            inputHeight: layout.inputHeight,
            title: { _ in "Hanlin" },
            subtitle: { _ in String(localized: "Ask about your tasks…") },
            backIdentifier: { _ in "gsd.hanlin.composer.back" },
            onOpen: { editorHandle.editor?.resignFirstResponder() },
            onBackgroundTap: { editorHandle.editor?.becomeFirstResponder() },
            onToolbarHeightChange: { toolbarHeight = $0 }) {
                VStack(alignment: .leading, spacing: 12) {
                    Button("Model settings", systemImage: "gearshape") {
                        expanded = false
                        page = nil
                        openModel()
                    }
                    Button("MCP", systemImage: "network") {
                        expanded = false
                        page = nil
                        openMCP()
                    }
                        .accessibilityIdentifier("gsd.assistant.mcp")
                }
                .buttonStyle(.plain).font(HanlinTypography.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            } detail: { _ in
                EmptyView()
            } input: {
                VStack(spacing: HanlinMorphStyle.inputControlsSpacing) {
                    NativeMultilineTextEditor(text: text, textHeight: $editorHeight,
                        placeholderText: String(localized: "Ask about your tasks…"),
                        minHeight: HanlinMorphStyle.editorMinimumHeight,
                        maxHeight: layout.editorMaximumHeight, usesAutomaticLineLimits: true,
                        onSendMessage: submit,
                        onLifecycleEvent: { view, event in
                            switch event {
                            case .attached: editorHandle.editor = view
                            case .detached: if editorHandle.editor === view { editorHandle.editor = nil }
                            case .focusChanged: break
                            }
                        },
                        readCurrentTextState: { draft.snapshot })
                        .frame(height: layout.editorHeight)
                        .padding(.horizontal, HanlinMorphStyle.modelSourceHorizontalInset)
                        .accessibilityIdentifier("gsd.assistant.prompt")
                    HStack(spacing: 8) {
                        Button(action: openModel) {
                            Text(modelName.isEmpty ? String(localized: "Choose model") : modelName)
                                .font(HanlinTypography.caption).lineLimit(1).foregroundStyle(.secondary)
                                .frame(minWidth: HanlinMorphStyle.inputControlHitSize,
                                       minHeight: HanlinMorphStyle.inputControlHitSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("gsd.assistant.model")
                        Spacer(minLength: 4)
                        Button(action: isRunning ? stop : submit) {
                            Image(systemName: isRunning ? "stop.fill" : "arrow.up")
                                .font(HanlinTypography.body.weight(.semibold))
                                .frame(width: HanlinMorphStyle.sendButtonSize, height: HanlinMorphStyle.sendButtonSize)
                                .foregroundStyle(.white)
                                .background(HanlinMorphStyle.blue, in: Circle())
                                .frame(minWidth: HanlinMorphStyle.inputControlHitSize,
                                       minHeight: HanlinMorphStyle.inputControlHitSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!isRunning && !maySend)
                        .accessibilityLabel(isRunning ? String(localized: "Stop AI") : String(localized: "Send to AI"))
                        .accessibilityIdentifier(isRunning ? "gsd.assistant.stop" : "gsd.assistant.send")
                    }
                    .padding(.leading, HanlinMorphStyle.modelSourceHorizontalInset)
                    .padding(.trailing, HanlinMorphStyle.inputControlsInset)
                }
                .padding(.top, HanlinMorphStyle.inputTopInset)
                .padding(.bottom, HanlinMorphStyle.inputControlsInset)
            }
    }

    private func submit() {
        guard !isRunning, maySend else { return }
        editorHandle.editor?.resignFirstResponder()
        expanded = false
        page = nil
        send()
    }
}

@MainActor
private final class EditorHandle {
    weak var editor: UITextView?
}
