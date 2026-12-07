import SwiftUI
import Charts
import enum GSDModel.Quadrant
import GSDStore
import GSDHanlinAgent
import UIKit
import Observation
import HanlinChatUI
import HanlinChatPresentation
import HanlinPresentationKit

/// One owner for conversation, draft, admissions and pending send across SDK surfaces.
@MainActor @Observable
final class GSDHanlinPanelState {
    let presentation = HanlinChatPresentationController()
    let draft = HanlinComposerDraft()
    var prepared = false
    var quickDraft = ""
    struct QuickPrompt {
        let text: String
        let localAccountID: String?
        let provider: String
        let expectedScope: GSDHanlinConversationScope?
    }
    var pendingQuickPrompt: QuickPrompt?
    var chatGPT = GSDChatGPTAccountState.shared
    var showChatGPTSettings = false
    var isPreparingRequest = false
    var sendTask: _Concurrency.Task<Void, Never>?
    var requestID: UUID?
    var assistant: GSDHanlinAssistantState
    var admission = GSDHanlinConversationAdmission()
    var loadedAdmission: GSDHanlinConversationAdmission.Lease?
    var cancellationDrain: _Concurrency.Task<Void, Never>?
    var restorationFailed = false
    var showRemoteBridgeSettings = false
    var chartBreakdown = "quadrant"
    var expandedWorkspace: GSDHanlinWorkspacePresentation?
    var showModelSettings = false
    var apiToken = ""
    var providerCredential: GSDHanlinProviderCredential?
    var providerCredentialLoaded = false
    var draftProvider = "OpenRouter"
    var draftModelID = ""
    var draftEndpoint = ""
    var followsConversation = true
    var conversationNearBottom = true
    var userScrollingConversation = false
    var configurationError: String?

    init(store: TaskStore) {
        assistant = GSDHanlinAssistantState(store: store)
    }

    @discardableResult
    func cancelRequest() -> _Concurrency.Task<Void, Never> {
        // Revoke credential preparation before a delayed lookup can start an old request.
        requestID = nil
        sendTask?.cancel()
        sendTask = nil
        isPreparingRequest = false
        let previous = cancellationDrain
        let current = assistant.cancelCurrentRequest()
        let drain = _Concurrency.Task { @MainActor in
            await previous?.value
            await current.value
        }
        cancellationDrain = drain
        return drain
    }

    func close() {
        admission.disconnect()
        loadedAdmission = nil
        cancelRequest()
        chatGPT.cancelSignIn()
        prepared = false
        pendingQuickPrompt = nil
        showModelSettings = false
        showChatGPTSettings = false
        showRemoteBridgeSettings = false
    }
}

/// In-app Hanlin assistant for tasks. The model endpoint and model are user-configured.
/// API tokens stay in the device Keychain (not UserDefaults, project files or conversation logs).
struct GSDHanlinAssistantView: View {
    @Environment(SessionStore.self) private var cloudSession
    @Bindable var panel: GSDHanlinPanelState
    private var chatGPT: GSDChatGPTAccountState { get { panel.chatGPT } nonmutating set { panel.chatGPT = newValue } }
    private var showChatGPTSettings: Bool { get { panel.showChatGPTSettings } nonmutating set { panel.showChatGPTSettings = newValue } }
    private var isPreparingRequest: Bool { get { panel.isPreparingRequest } nonmutating set { panel.isPreparingRequest = newValue } }
    private var sendTask: _Concurrency.Task<Void, Never>? { get { panel.sendTask } nonmutating set { panel.sendTask = newValue } }
    private var requestID: UUID? { get { panel.requestID } nonmutating set { panel.requestID = newValue } }
    private var assistant: GSDHanlinAssistantState { get { panel.assistant } nonmutating set { panel.assistant = newValue } }
    private var admission: GSDHanlinConversationAdmission { get { panel.admission } nonmutating set { panel.admission = newValue } }
    private var loadedAdmission: GSDHanlinConversationAdmission.Lease? { get { panel.loadedAdmission } nonmutating set { panel.loadedAdmission = newValue } }
    private var cancellationDrain: _Concurrency.Task<Void, Never>? { get { panel.cancellationDrain } nonmutating set { panel.cancellationDrain = newValue } }
    private var restorationFailed: Bool { get { panel.restorationFailed } nonmutating set { panel.restorationFailed = newValue } }
    private var showRemoteBridgeSettings: Bool { get { panel.showRemoteBridgeSettings } nonmutating set { panel.showRemoteBridgeSettings = newValue } }
    private var prompt: String { get { panel.draft.text } nonmutating set { panel.draft.text = newValue } }
    private var chartBreakdown: String { get { panel.chartBreakdown } nonmutating set { panel.chartBreakdown = newValue } }
    private var expandedWorkspace: GSDHanlinWorkspacePresentation? { get { panel.expandedWorkspace } nonmutating set { panel.expandedWorkspace = newValue } }
    private var showModelSettings: Bool { get { panel.showModelSettings } nonmutating set { panel.showModelSettings = newValue } }
    private var apiToken: String { get { panel.apiToken } nonmutating set { panel.apiToken = newValue } }
    private var providerCredential: GSDHanlinProviderCredential? { get { panel.providerCredential } nonmutating set { panel.providerCredential = newValue } }
    private var providerCredentialLoaded: Bool { get { panel.providerCredentialLoaded } nonmutating set { panel.providerCredentialLoaded = newValue } }
    private var draftProvider: String { get { panel.draftProvider } nonmutating set { panel.draftProvider = newValue } }
    private var draftModelID: String { get { panel.draftModelID } nonmutating set { panel.draftModelID = newValue } }
    private var draftEndpoint: String { get { panel.draftEndpoint } nonmutating set { panel.draftEndpoint = newValue } }
    private var followsConversation: Bool { get { panel.followsConversation } nonmutating set { panel.followsConversation = newValue } }
    private var conversationNearBottom: Bool { get { panel.conversationNearBottom } nonmutating set { panel.conversationNearBottom = newValue } }
    private var userScrollingConversation: Bool { get { panel.userScrollingConversation } nonmutating set { panel.userScrollingConversation = newValue } }
    private var configurationError: String? { get { panel.configurationError } nonmutating set { panel.configurationError = newValue } }

    @State private var composerHeight: CGFloat = 110
    private let taskStore: TaskStore
    let remoteBridge: GSDRemoteBridgeState?

    @AppStorage("gsd.hanlin.provider") private var provider = "OpenRouter"
    @AppStorage("gsd.hanlin.model") private var modelID = ""
    @AppStorage("gsd.hanlin.endpoint") private var endpoint = "https://openrouter.ai/api/v1"

    init(store: TaskStore, remoteBridge: GSDRemoteBridgeState?, panel: GSDHanlinPanelState) {
        taskStore = store
        self.remoteBridge = remoteBridge
        self.panel = panel
    }

    private var configuredToken: String { providerCredential?.credential ?? "" }

    private var isNativeProviderFixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--demo-seed") &&
            ProcessInfo.processInfo.arguments.contains("--gsd-native-hanlin-fixture")
        #else
        false
        #endif
    }

    private var conversationAdmission: GSDHanlinConversationAdmission.Lease? {
        admission.lease(
            session: cloudSession, provider: provider,
            providerAccountID: provider == "ChatGPT"
                ? (chatGPT.canUsePlan ? chatGPT.activeID : nil)
                : providerCredential?.conversationAccountID(endpoint: endpoint),
            isNativeProviderFixture: isNativeProviderFixture)
    }

    var body: some View {
        let renderedAdmission = conversationAdmission
        let isCurrentConversation = renderedAdmission != nil && loadedAdmission == renderedAdmission
        let visibleMessages = isCurrentConversation ? assistant.messages : []
        let approvalOwner = assistant
        let approvalID = isCurrentConversation ? approvalOwner.pendingApprovalID : nil
        let approvalRequest = approvalOwner.pendingApproval
        GeometryReader { geometry in
            HanlinChatView(shell: .init(id: "gsd.agent", title: "Hanlin AI")) {
                VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if visibleMessages.isEmpty {
                    ContentUnavailableView {
                        Label("Task AI assistant", systemImage: "sparkles")
                    } description: {
                        Text("Ask for task summaries, planning, priority changes, or a dashboard. Writes require your approval.")
                    }
                }
                            ForEach(visibleMessages) { entry in
                                Group {
                                    switch entry.role {
                                    case .user:
                                        HStack {
                                            Spacer(minLength: 36)
                                            HanlinUserMessageBubble(text: entry.text,
                                                containerWidth: max(160, geometry.size.width - 30)) {
                                                Button("Copy", systemImage: "doc.on.doc") {
                                                    UIPasteboard.general.string = entry.text
                                                }
                                            }
                                        }
                                    case .assistant:
                                        HanlinAssistantMessageBubble(isResponding: assistant.isRunning) {
                                            HanlinMarkdownView(text: entry.text)
                                        }
                                    case .status:
                                        Text(AssistantCopy.message(entry))
                                            .font(HanlinTypography.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .id(entry.id)
                            }
                            if isCurrentConversation, assistant.dashboard != nil {
                                TimelineView(.everyMinute) { context in
                                    if let dashboard = assistant.dashboard(at: context.date) {
                                        visualDashboard(dashboard, admission: renderedAdmission)
                                    }
                                }
                            }
                            if isCurrentConversation, let request = assistant.workspace {
                                VStack(alignment: .leading, spacing: 8) {
                                    GSDTaskWorkspaceView(store: taskStore, request: request, isActive: {
                                        renderedAdmission != nil && conversationAdmission == renderedAdmission
                                    })
                                        .id(request)
                                        .frame(height: min(580, max(320, geometry.size.height - composerHeight - 72)))
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                    Button("Expand task workspace", systemImage: "arrow.up.left.and.arrow.down.right") {
                                        openWorkspace(request, admission: renderedAdmission)
                                    }
                                    .accessibilityIdentifier("gsd.assistant.expand-workspace")
                                }
                            }
                            if isCurrentConversation, assistant.isRunning {
                                HanlinActivityTitle(String(localized: "Working…"), font: HanlinTypography.body, isActive: true)
                                    .id("progress")
                            }
                        }.padding(15)
                    }
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        let visibleBottom = geometry.contentOffset.y + geometry.containerSize.height
                        return visibleBottom >= geometry.contentSize.height + geometry.contentInsets.bottom - 80
                    } action: { _, nearBottom in
                        conversationNearBottom = nearBottom
                        if userScrollingConversation { followsConversation = nearBottom }
                    }
                    .onScrollPhaseChange { _, phase in
                        let wasUserScrolling = userScrollingConversation
                        userScrollingConversation = phase == .tracking || phase == .interacting ||
                            phase == .decelerating
                        if wasUserScrolling, phase == .idle {
                            followsConversation = conversationNearBottom
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("gsd.assistant.conversation")
                    .onChange(of: loadedAdmission) { _, _ in
                        if isCurrentConversation, let last = assistant.messages.last?.id {
                            proxy.scrollTo(last, anchor: .bottom)
                        }
                    }
                    .onChange(of: assistant.transcriptRevision) { _, _ in
                        if isCurrentConversation, followsConversation, !userScrollingConversation,
                           let last = assistant.messages.last?.id {
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last, anchor: .bottom) }
                        }
                    }
                }
                if isCurrentConversation, let failure = assistant.failure {
                    Text(GSDChatGPTCopy.error(failure)).font(.caption).foregroundStyle(.red).padding(.horizontal)
                } else if isCurrentConversation, let error = assistant.errorMessage {
                    Text(AssistantCopy.status(error)).font(.caption).foregroundStyle(.red).padding(.horizontal)
                }
                if let configurationError {
                    Text(configurationError).font(.caption).foregroundStyle(.red).padding(.horizontal)
                }
                if restorationFailed, !isPreparingRequest {
                    Button("Retry") { Task { await resetAssistantConversation() } }
                }
                if provider == "ChatGPT", chatGPT.canUsePlan {
                    HStack {
                        Text("Using ChatGPT plan")
                        Spacer()
                        Link("Manage usage", destination: URL(string: "https://chatgpt.com/settings/usage")!)
                    }.font(.caption).padding(.horizontal)
                }
                }
                .padding(.bottom, composerHeight + 12)
            } composer: {
                GSDHanlinComposer(
                    draft: panel.draft, availableHeight: geometry.size.height,
                    modelName: modelID, isRunning: assistant.isRunning ||
                        (isPreparingRequest && isCurrentConversation && assistant.isConversationReady),
                    canSend: isCurrentConversation && assistant.isConversationReady && !isPreparingRequest,
                    openModel: openModelSettings, openMCP: { showRemoteBridgeSettings = true },
                    send: send, stop: { cancelAssistantRequest() })
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height.isFinite, height > 0, abs(height - composerHeight) > 1 {
                        composerHeight = height
                    }
                }
            }
        }
            .onAppear {
                admission.connect(session: cloudSession) { invalidateAssistantConversation() }
                if !panel.prepared {
                    loadProviderCredential()
                    panel.prepared = true
                    if provider == "ChatGPT" ? !chatGPT.canUsePlan : modelID.isEmpty {
                        openModelSettings()
                    }
                }
            }
            .onChange(of: provider) { _, selected in
                if selected != "ChatGPT" {
                    cancelAssistantRequest()
                    loadProviderCredential()
                }
            }
            .task(id: conversationAdmission) {
                await resetAssistantConversation()
                if !Task.isCancelled { consumeQuickPrompt() }
            }
            .onChange(of: assistant.workspace) { _, request in
                if request != nil, panel.presentation.mode == .sheet {
                    panel.presentation.detent = .large
                }
            }
            .onChange(of: cloudSession.currentUserID) { _, _ in
                cancelAssistantRequest()
                panel.presentation.dismiss()
            }
            .fullScreenCover(item: $panel.expandedWorkspace) { sheet in
                if conversationAdmission == sheet.admission {
                    GSDTaskWorkspaceSheet(store: taskStore, request: sheet.request, isActive: {
                        conversationAdmission == sheet.admission
                    })
                } else {
                    ProgressView(String(localized: "Loading tasks…"))
                }
            }
            .sheet(isPresented: $panel.showModelSettings) { settings }
            .sheet(isPresented: $panel.showRemoteBridgeSettings) {
                GSDCloudConnectionView().environment(cloudSession)
            }
            .confirmationDialog(
                "Allow the AI to modify your tasks?",
                isPresented: Binding(
                    get: {
                        renderedAdmission != nil && conversationAdmission == renderedAdmission &&
                            !showModelSettings && !showRemoteBridgeSettings && approvalID != nil &&
                            approvalOwner.pendingApprovalID == approvalID
                    },
                    set: { presented in
                        if !presented, !showModelSettings, !showRemoteBridgeSettings, let approvalID {
                            // A delayed dismissal may only resolve the approval this dialog showed.
                            _Concurrency.Task { @MainActor [approvalOwner, approvalID] in
                                approvalOwner.resolveApproval(false, approvalID: approvalID)
                            }
                        }
                    }),
                titleVisibility: .visible
            ) {
                if let approvalID {
                    Button("Allow change") {
                        guard let renderedAdmission, conversationAdmission == renderedAdmission,
                              loadedAdmission == renderedAdmission, assistant === approvalOwner else { return }
                        approvalOwner.resolveApproval(true, approvalID: approvalID)
                    }
                    .accessibilityIdentifier("gsd.assistant.allow-change")
                    Button("Deny", role: .cancel) {
                        approvalOwner.resolveApproval(false, approvalID: approvalID)
                    }
                }
            } message: {
                Text(approvalRequest.map { AssistantCopy.approval($0.description) } ?? String(localized: "The requested change needs approval."))
            }
            .gsdRemoteWriteApproval(bridge: remoteBridge, isActive: {
                !showModelSettings && !showRemoteBridgeSettings && assistant.pendingApproval == nil
            })
    }

    @ViewBuilder
    private func visualDashboard(_ summary: GSDHanlinDashboard,
                                 admission renderedAdmission: GSDHanlinConversationAdmission.Lease?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("GSD task dashboard").font(.headline)
            HStack {
                Label("\(summary.open) open", systemImage: "circle.dotted")
                Spacer()
                Label("\(summary.completed) done", systemImage: "checkmark.circle")
            }.font(.caption)
            Picker("Chart breakdown", selection: $panel.chartBreakdown) {
                Text("Priority matrix").tag("quadrant")
                Text("Status").tag("status")
            }
            .pickerStyle(.segmented)
            Chart(summary.buckets(mode: chartBreakdown)) { bucket in
                BarMark(x: .value(String(localized: "Group"), AssistantCopy.bucket(bucket.name)),
                        y: .value(String(localized: "Tasks"), bucket.value))
                    .foregroundStyle(by: .value(String(localized: "Group"), AssistantCopy.bucket(bucket.name)))
            }
            .chartLegend(.hidden)
            .frame(height: 180)
            .accessibilityLabel("Interactive task metrics")
            ScrollView(.horizontal) {
                HStack {
                    ForEach(summary.buckets(mode: chartBreakdown)) { bucket in
                        Button {
                            guard let renderedAdmission, conversationAdmission == renderedAdmission else { return }
                            if let request = GSDHanlinDashboard.workspaceRequest(
                                bucket: bucket.name, mode: chartBreakdown, tasks: taskStore.tasks) {
                                openWorkspace(request, admission: renderedAdmission)
                            }
                        } label: {
                            HStack {
                                Text(AssistantCopy.bucket(bucket.name))
                                Text(bucket.value, format: .number).monospacedDigit()
                                Image(systemName: "arrow.up.right")
                            }
                        }
                        .buttonStyle(.bordered)
                        .accessibilityHint("Task workspace")
                        .accessibilityIdentifier("gsd.assistant.dashboard.\(chartBreakdown).\(bucket.name)")
                    }
                }
            }
            Text("\(summary.overdue) overdue · \(summary.estimatedOpenMinutes) estimated minutes remaining")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("AI provider") {
                    Picker("Provider", selection: $panel.draftProvider) {
                        Text("ChatGPT plan").tag("ChatGPT")
                        Text("OpenRouter").tag("OpenRouter")
                        Text("OpenAI").tag("OpenAI")
                        Text("Anthropic").tag("Anthropic")
                        Text("Google").tag("Google")
                        Text("Other compatible").tag("Other")
                    }
                    if draftProvider == "ChatGPT" {
                        Button("Continue with ChatGPT") { showChatGPTSettings = true }
                            .accessibilityIdentifier("hanlin.chatgpt.settings")
                        Text(chatGPT.status).font(.caption).foregroundStyle(.secondary)
                        if !chatGPT.selectedModelID.isEmpty {
                            LabeledContent("Model", value: chatGPT.selectedModelID)
                        }
                    } else {
                        TextField("Model identifier", text: $panel.draftModelID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("HTTPS API base URL", text: $panel.draftEndpoint)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        SecureField("API key", text: $panel.apiToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("The API key is saved only in your device Keychain. An API provider may charge for usage. This is not ChatGPT account sign-in.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let configurationError {
                    Text(configurationError).foregroundStyle(.red)
                }
                if draftProvider != "ChatGPT", !providerCredentialLoaded {
                    if configurationError == nil {
                        Text("The device Keychain is unavailable. Unlock the device and reopen this screen.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Retry") { loadProviderCredential() }
                        .accessibilityIdentifier("gsd.assistant.retry-provider-credential")
                }
            }
            .navigationTitle("Hanlin model settings")
            .sheet(isPresented: $panel.showChatGPTSettings) {
                GSDChatGPTSettingsView(account: chatGPT) {
                    await cancelAssistantRequest().value
                    await resetAssistantConversation()
                }
            }
            .gsdRemoteWriteApproval(bridge: remoteBridge)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        apiToken = configuredToken
                        showModelSettings = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if draftProvider == "ChatGPT" {
                            guard chatGPT.canUsePlan else {
                                configurationError = String(localized: "Connect ChatGPT and enable plan usage first.")
                                return
                            }
                            configurationError = nil
                            cancelAssistantRequest()
                            commitModelSettings()
                            showModelSettings = false
                            return
                        }
                        guard let url = URL(string: draftEndpoint), url.scheme == "https", url.host != nil,
                              !draftModelID.isEmpty else {
                            configurationError = String(localized: "Enter an HTTPS endpoint and a model identifier.")
                            return
                        }
                        cancelAssistantRequest()
                        do {
                            let saved = try GSDHanlinProviderKeychain.store.save(apiToken)
                            providerCredential = saved
                            providerCredentialLoaded = true
                            apiToken = saved?.credential ?? ""
                            configurationError = nil
                            commitModelSettings()
                            showModelSettings = false
                        } catch {
                            configurationError = String(localized: "Keychain could not securely store this credential.")
                        }
                    }
                    .disabled(draftProvider != "ChatGPT" && !providerCredentialLoaded && apiToken.isEmpty)
                }
            }
        }
    }

    @MainActor
    private func openModelSettings() {
        loadProviderCredential()
        draftProvider = provider
        draftModelID = modelID
        draftEndpoint = endpoint
        apiToken = configuredToken
        showModelSettings = true
    }

    @MainActor
    private func commitModelSettings() {
        provider = draftProvider
        modelID = draftModelID
        endpoint = draftEndpoint
    }

    @MainActor
    private func loadProviderCredential() {
        guard !isNativeProviderFixture else {
            providerCredentialLoaded = true
            return
        }
        do {
            providerCredential = try GSDHanlinProviderKeychain.store.read()
            providerCredentialLoaded = true
            apiToken = configuredToken
        } catch {
            providerCredentialLoaded = false
            providerCredential = nil
            apiToken = ""
            if provider != "ChatGPT" {
                configurationError = String(localized: "The device Keychain is unavailable. Unlock the device and reopen this screen.")
            }
        }
    }

    @MainActor
    private func openWorkspace(_ request: GSDTaskWorkspaceRequest = .init(),
                               admission expected: GSDHanlinConversationAdmission.Lease?) {
        guard let expected, conversationAdmission == expected else { return }
        expandedWorkspace = .init(admission: expected, request: request)
    }

    @MainActor
    private func invalidateAssistantConversation() {
        // Called synchronously by the original account's willSet observation, before a UI render.
        loadedAdmission = nil
        expandedWorkspace = nil
        cancelAssistantRequest()
    }

    @MainActor
    @discardableResult
    private func cancelAssistantRequest() -> _Concurrency.Task<Void, Never> {
        panel.cancelRequest()
    }

    @MainActor
    private func resetAssistantConversation() async {
        let scope = conversationAdmission
        if let scope, loadedAdmission == scope, assistant.isConversationReady { return }
        let previous = assistant
        let cancellation = cancelAssistantRequest()
        let resetID = UUID()
        requestID = resetID
        isPreparingRequest = true
        loadedAdmission = nil
        restorationFailed = false
        followsConversation = true
        conversationNearBottom = true
        userScrollingConversation = false
        prompt = ""
        expandedWorkspace = nil
        configurationError = nil
        defer {
            if requestID == resetID {
                requestID = nil
                isPreparingRequest = false
            }
        }
        await cancellation.value
        guard let scope, requestID == resetID, assistant === previous,
              conversationAdmission == scope, !Task.isCancelled else { return }
        do {
            let restored = try GSDHanlinAssistantState(store: taskStore, scope: scope.scope)
            assistant = restored
            await restored.restoreConversation()
            guard requestID == resetID, assistant === restored,
                  conversationAdmission == scope, !Task.isCancelled else { return }
            loadedAdmission = scope
            restorationFailed = !restored.isConversationReady
        } catch {
            guard requestID == resetID, conversationAdmission == scope else { return }
            restorationFailed = true
            configurationError = String(localized: "The saved conversation could not be read. Its existing data has been preserved.")
        }
    }

    private func consumeQuickPrompt() {
        guard let pending = panel.pendingQuickPrompt else { return }
        guard pending.localAccountID == cloudSession.currentUserID,
              pending.provider == provider else {
            panel.pendingQuickPrompt = nil
            return
        }
        if let expected = pending.expectedScope {
            guard let actual = conversationAdmission?.scope else { return }
            guard expected == actual else {
                panel.pendingQuickPrompt = nil
                return
            }
        }
        panel.pendingQuickPrompt = nil
        prompt = pending.text
        if let expected = pending.expectedScope,
           let admission = conversationAdmission, admission.scope == expected,
           loadedAdmission == admission, assistant.isConversationReady,
           (provider == "ChatGPT" ? chatGPT.canUsePlan : !configuredToken.isEmpty && !modelID.isEmpty) {
            send()
        }
    }

    private func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let scope = conversationAdmission
        guard let scope, !text.isEmpty, !assistant.isRunning, !isPreparingRequest,
              loadedAdmission == scope, assistant.isConversationReady else { return }
        let id = UUID()
        requestID = id
        isPreparingRequest = true
        followsConversation = true
        userScrollingConversation = false
        configurationError = nil
        prompt = ""
        let sendingAssistant = assistant
        let nativeFixture = isNativeProviderFixture
        // The explicit simulator fixture never reads a real provider credential
        // into its request and never changes Keychain or saved model settings.
        let selectedProvider = nativeFixture ? "OpenAI" : provider
        let selectedModel = nativeFixture ? "gsd-native-fixture" : modelID
        let selectedEndpoint = nativeFixture ? "https://gsd-workspace-acceptance.invalid/v1" : endpoint
        let selectedCredential = nativeFixture ? "gsd-native-fixture" : configuredToken
        sendTask = Task { @MainActor in
            defer {
                if requestID == id { isPreparingRequest = false; sendTask = nil; requestID = nil }
            }
            do {
                if selectedProvider == "ChatGPT" {
                    let access = try await chatGPT.accessForInference()
                    try Task.checkCancellation()
                    guard requestID == id, assistant === sendingAssistant,
                          loadedAdmission == scope, conversationAdmission == scope else { return }
                    await sendingAssistant.send(text, modelID: access.modelID,
                        endpoint: "https://api.openai.com/v1/responses",
                        credential: access.token, provider: "ChatGPT")
                } else {
                    try Task.checkCancellation()
                    guard requestID == id, assistant === sendingAssistant,
                          loadedAdmission == scope, conversationAdmission == scope else { return }
                    await sendingAssistant.send(text, modelID: selectedModel, endpoint: selectedEndpoint,
                                                credential: selectedCredential, provider: selectedProvider)
                }
            } catch is CancellationError {
                if requestID == id, prompt.isEmpty { prompt = text }
            } catch {
                guard requestID == id, assistant === sendingAssistant,
                          loadedAdmission == scope, conversationAdmission == scope else { return }
                configurationError = String(format: String(localized: "ChatGPT access failed: %@"), GSDChatGPTCopy.error(error))
                if prompt.isEmpty { prompt = text }
            }
        }
    }
}

// Each presentation hosts its own dialog; only the foreground surface is active.
private struct GSDRemoteWriteApprovalModifier: ViewModifier {
    let bridge: GSDRemoteBridgeState?
    let isActive: @MainActor () -> Bool

    func body(content: Content) -> some View {
        let owner = bridge
        let approvalID = owner?.pendingApprovalID
        let request = owner?.pendingApproval
        content.confirmationDialog(
            "Allow this change from ChatGPT?",
            isPresented: Binding(
                get: { isActive() && approvalID != nil && owner?.pendingApprovalID == approvalID },
                set: { presented in
                    if !presented, isActive(), let owner, let approvalID {
                        _Concurrency.Task { @MainActor [owner, approvalID] in
                            owner.resolveApproval(false, approvalID: approvalID)
                        }
                    }
                }),
            titleVisibility: .visible
        ) {
            if let owner, let approvalID {
                Button("Allow change") { owner.resolveApproval(true, approvalID: approvalID) }
                Button("Deny", role: .cancel) { owner.resolveApproval(false, approvalID: approvalID) }
            }
        } message: {
            Text(request.map { AssistantCopy.approval($0.description) } ??
                 String(localized: "ChatGPT requests permission to modify GSD tasks."))
        }
    }
}

extension View {
    @MainActor
    func gsdRemoteWriteApproval(
        bridge: GSDRemoteBridgeState?,
        isActive: @escaping @MainActor () -> Bool = { true }
    ) -> some View {
        modifier(GSDRemoteWriteApprovalModifier(bridge: bridge, isActive: isActive))
    }
}

/// Only framework-generated labels enter these lookups. Task titles and chat content stay verbatim.
private enum AssistantCopy {
    private static func localized(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    static func toolName(_ alias: String) -> String {
        guard let spec = GSDHanlinToolCatalog.specs.first(where: { $0.alias == alias }) else { return alias }
        return localized(spec.title)
    }

    static func message(_ entry: GSDHanlinMessage) -> String {
        switch entry.role {
        case .status: return status(entry.text)
        case .assistant where entry.text == "No reply text. Review the tool activity or try again.":
            return String(localized: "No reply text. Review the tool activity or try again.")
        case .assistant where entry.text == "The AI request failed.":
            return String(localized: "The AI request failed.")
        default: return entry.text
        }
    }

    static func bucket(_ name: String) -> String {
        Quadrant(rawValue: name)?.title ?? localized(name)
    }

    static func approval(_ description: String) -> String {
        guard let separator = description.range(of: ": ") else { return localized(description) }
        let action = localized(String(description[..<separator.lowerBound]))
        let selection = String(description[separator.upperBound...])
        return String(localized: "\(action): \(selection)")
    }

    static func status(_ message: String) -> String {
        if let separator = message.range(of: ": ") {
            let prefix = message[..<separator.lowerBound]
            let detail = String(message[separator.upperBound...])
            switch prefix {
            case "Tool failed": return String(localized: "Tool failed: \(toolName(detail))")
            case "Tool completed": return String(localized: "Tool completed: \(toolName(detail))")
            case "Reviewing tool": return String(localized: "Reviewing tool: \(toolName(detail))")
            case "Bridge temporarily unavailable":
                return String(localized: "Bridge temporarily unavailable: \(localized(detail))")
            default: break
            }
        }
        let pairingPrompt = "Enter this code in ChatGPT connection (expires in "
        if message.hasPrefix(pairingPrompt), message.hasSuffix(" minutes)"),
           let minutes = Int(message.dropFirst(pairingPrompt.count).dropLast(" minutes)".count)) {
            return String(localized: "Enter this code in ChatGPT. It expires in \(minutes) minutes.")
        }
        if message.hasPrefix("Bridge HTTP "), let code = Int(message.dropFirst(12).prefix(while: \.isNumber)) {
            return code == 401
                ? String(localized: "Bridge error \(code). Pair the iPad again.")
                : String(localized: "Bridge error \(code).")
        }
        return localized(message)
    }
}
