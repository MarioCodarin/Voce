import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VoceKit

/// Shared mutable draft state for configuring OpenRouter, Custom OpenAI, or Azure AI Foundry.
/// Never reads Keychain values just to render UI; checks `Secrets.hasStoredKey(for:)` instead.
@MainActor
@Observable
final class ProviderDraft {
    var kind: ProviderKind = VoceSettings.providerKind
    var openRouterModel: TranscriptionModel = VoceSettings.model
    var customConfig: CustomOpenAIConfig = VoceSettings.customOpenAIConfig
    var azureConfig: AzureFoundryConfig = VoceSettings.azureFoundryConfig

    var apiKeyInput = ""
    var revealKey = false
    var removeKeyRequested = false
    var statusMessage = ""
    var statusIsError = false
    var isChecking = false
    private var revision = 0

    func reload() {
        kind = VoceSettings.providerKind
        openRouterModel = VoceSettings.model
        customConfig = VoceSettings.customOpenAIConfig
        azureConfig = VoceSettings.azureFoundryConfig
        apiKeyInput = ""
        removeKeyRequested = false
        statusMessage = ""
        statusIsError = false
        revision += 1
    }

    var activeProfile: ProviderProfile {
        switch kind {
        case .openRouter: .openRouter(model: openRouterModel)
        case .customOpenAI: .customOpenAI(customConfig)
        case .azureFoundry: .azureFoundry(azureConfig)
        }
    }

    var keyPlaceholder: String {
        if Secrets.hasStoredKey(for: kind) {
            return Copy.keyPlaceholderSaved
        }
        switch kind {
        case .openRouter:
            return Copy.onboardingKeyPlaceholder
        case .customOpenAI:
            return customConfig.requiresAPIKey ? Copy.keyGenericPlaceholder : Copy.keyOptionalPlaceholder
        case .azureFoundry:
            return Copy.keyGenericPlaceholder
        }
    }

    var keySourceText: String {
        switch Secrets.source(for: kind) {
        case .environment: return Copy.keySourceEnvironment(for: kind)
        case .keychain: return Copy.keySourceKeychain
        case .file: return Copy.keySourceFile(for: kind)
        case .none:
            if kind == .customOpenAI && !customConfig.requiresAPIKey {
                return Copy.requiresAPIKeyHelp
            }
            return Copy.keySourceNone
        }
    }

    func selectKind(_ newKind: ProviderKind) {
        guard newKind != kind else { return }
        kind = newKind
        apiKeyInput = ""
        removeKeyRequested = false
        statusMessage = ""
        statusIsError = false
    }

    func importKeyFromFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .text]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
            setStatus(Copy.importFailed, error: true)
            return
        }
        let first = contents
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        apiKeyInput = first
        removeKeyRequested = false
        if !Secrets.isPlausible(first, for: kind) {
            setStatus(invalidShapeMessage, error: true)
        } else {
            setStatus(Copy.onboardingValid, error: false)
        }
    }

    func requestRemoveKey() {
        removeKeyRequested = true
        apiKeyInput = ""
        setStatus(Copy.keyRemovePending, error: true)
    }

    func verifyConnection() {
        guard !isChecking else { return }
        let typed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = activeProfile

        if !typed.isEmpty && !Secrets.isPlausible(typed, for: kind) {
            setStatus(invalidShapeMessage, error: true)
            return
        }

        let effectiveKey: String
        if !typed.isEmpty {
            effectiveKey = typed
        } else if Secrets.hasKey(for: kind) {
            // Only read stored key when the user explicitly clicks Check/Test Connection.
            effectiveKey = Secrets.apiKey(for: kind)
        } else if !profile.requiresAPIKey {
            effectiveKey = ""
        } else {
            setStatus(Copy.keySourceNone, error: true)
            return
        }

        isChecking = true
        setStatus(Copy.keyChecking, error: false)

        Task { @MainActor in
            defer { isChecking = false }
            do {
                let info = try await KeyChecker.check(profile: profile, apiKey: effectiveKey)
                if let remaining = info.remaining {
                    setStatus(Copy.keyValid + " · " + Copy.creditRemaining(String(format: "%.2f", remaining)), error: false)
                } else if let detail = info.detail, !detail.isEmpty {
                    setStatus(Copy.connectionValid + " · " + detail, error: false)
                } else {
                    setStatus(Copy.connectionValid, error: false)
                }
            } catch {
                let message = (error as? TranscribeError)?.message(for: Copy.lang) ?? error.localizedDescription
                setStatus(message, error: true)
            }
        }
    }

    /// Persists provider settings and optional key update. Returns `(ok, message)`.
    @discardableResult
    func save(requireCredentials: Bool = false) -> (Bool, String) {
        let typed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let wantsRemove = removeKeyRequested && typed.isEmpty

        if requireCredentials && typed.isEmpty && !Secrets.hasCredentials(for: activeProfile) {
            let msg = Copy.onboardingRequired
            setStatus(msg, error: true)
            return (false, msg)
        }

        if !typed.isEmpty && !Secrets.isPlausible(typed, for: kind) {
            let msg = invalidShapeMessage
            setStatus(msg, error: true)
            return (false, msg)
        }

        VoceSettings.providerKind = kind
        VoceSettings.model = openRouterModel
        VoceSettings.customOpenAIConfig = customConfig
        VoceSettings.azureFoundryConfig = azureConfig

        let keySaved: Bool
        if wantsRemove {
            keySaved = Secrets.clear(for: kind)
        } else if !typed.isEmpty {
            keySaved = Secrets.store(key: typed, for: kind)
        } else {
            keySaved = true
        }

        guard keySaved else {
            setStatus(Copy.saveKeyFailed, error: true)
            return (false, Copy.saveKeyFailed)
        }

        apiKeyInput = ""
        removeKeyRequested = false
        if wantsRemove {
            let msg = Secrets.source(for: kind) == .environment ? Copy.keyRemovedEnv : Copy.keyRemoved
            return (true, msg)
        }
        return (true, Copy.saved)
    }

    private var invalidShapeMessage: String {
        kind == .openRouter ? Copy.onboardingInvalidShape : Copy.keyInvalidGeneric
    }

    private func setStatus(_ message: String, error: Bool) {
        statusMessage = message
        statusIsError = error
    }
}

/// Reusable provider + key + model configuration card shared by Settings and Onboarding.
struct ProviderFormView: View {
    @Bindable var draft: ProviderDraft
    var showRemoveButton: Bool = true
    var showModelPickerForOpenRouter: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(Copy.providerLabel)
                    .font(VoceTheme.FontStyle.labelStrong)
                    .foregroundStyle(VoceTheme.ink)

                Picker(Copy.providerLabel, selection: Binding(
                    get: { draft.kind },
                    set: { draft.selectKind($0) }
                )) {
                    Text(Copy.providerLabel == "Provider" ? "OpenRouter" : "OpenRouter").tag(ProviderKind.openRouter)
                    Text(Copy.providerCustom).tag(ProviderKind.customOpenAI)
                    Text("Azure AI Foundry").tag(ProviderKind.azureFoundry)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            switch draft.kind {
            case .openRouter:
                openRouterFields
            case .customOpenAI:
                customOpenAIFields
            case .azureFoundry:
                azureFields
            }

            keyCard
        }
    }

    // MARK: - Provider-specific fields

    @ViewBuilder
    private var openRouterFields: some View {
        if showModelPickerForOpenRouter {
            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(Copy.modelLabel)
                        .font(VoceTheme.FontStyle.labelStrong)
                        .foregroundStyle(VoceTheme.ink)

                    Picker(Copy.modelLabel, selection: $draft.openRouterModel) {
                        ForEach(TranscriptionModel.allCases, id: \.self) { model in
                            Text(model.displayName).tag(model)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(draft.openRouterModel.caption(for: Copy.lang))
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
            }
        }
    }

    private var customOpenAIFields: some View {
        VoceCard(padding: Space.m) {
            VStack(alignment: .leading, spacing: Space.m) {
                labeledField(Copy.providerNameLabel, text: $draft.customConfig.displayName, placeholder: "OpenAI / Groq / Local Whisper")
                labeledField(Copy.baseURLLabel, text: $draft.customConfig.baseURLString, placeholder: "https://api.openai.com/v1", mono: true)

                HStack(spacing: Space.m) {
                    labeledField(Copy.sttModelLabel, text: $draft.customConfig.sttModelID, placeholder: "whisper-1", mono: true)
                    labeledField(Copy.chatModelLabel, text: $draft.customConfig.chatModelID, placeholder: "gpt-4o-mini", mono: true)
                }

                Text(Copy.chatModelHelp)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)

                Toggle(isOn: $draft.customConfig.requiresAPIKey) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Copy.requiresAPIKeyLabel)
                            .font(VoceTheme.FontStyle.label)
                        Text(Copy.requiresAPIKeyHelp)
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(VoceTheme.muted)
                    }
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $draft.customConfig.supportsSamplingParameters) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Copy.supportsTemperatureLabel)
                            .font(VoceTheme.FontStyle.label)
                        Text(Copy.supportsTemperatureHelp)
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(VoceTheme.muted)
                    }
                }
                .toggleStyle(.checkbox)
            }
        }
    }

    private var azureFields: some View {
        VoceCard(padding: Space.m) {
            VStack(alignment: .leading, spacing: Space.m) {
                labeledField(Copy.speechURLLabel, text: $draft.azureConfig.speechURLString, placeholder: "https://<resource>.cognitiveservices.azure.com/speechtotext/transcriptions:transcribe?api-version=2025-10-15", mono: true)
                labeledField(Copy.chatBaseURLLabel, text: $draft.azureConfig.chatBaseURLString, placeholder: "https://<resource>.services.ai.azure.com/openai/v1", mono: true)

                HStack(spacing: Space.m) {
                    labeledField(Copy.sttModelLabel, text: $draft.azureConfig.sttModelID, placeholder: "mai-transcribe-2.5", mono: true)
                    labeledField(Copy.chatModelLabel, text: $draft.azureConfig.chatModelID, placeholder: "gpt-6-luna", mono: true)
                }

                HStack(spacing: Space.m) {
                    Toggle(isOn: $draft.azureConfig.supportsSamplingParameters) {
                        Text(Copy.supportsTemperatureLabel)
                            .font(VoceTheme.FontStyle.label)
                    }
                    .toggleStyle(.checkbox)

                    Spacer()

                    if !draft.azureConfig.supportsSamplingParameters {
                        HStack(spacing: Space.s) {
                            Text(Copy.reasoningEffortLabel)
                                .font(VoceTheme.FontStyle.caption)
                                .foregroundStyle(VoceTheme.muted)
                            Picker(Copy.reasoningEffortLabel, selection: $draft.azureConfig.reasoningEffort) {
                                Text("none").tag("none")
                                Text("low").tag("low")
                                Text("medium").tag("medium")
                                Text("high").tag("high")
                            }
                            .labelsHidden()
                            .frame(width: 96)
                        }
                    }
                }

                Text(Copy.supportsTemperatureHelp)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)
            }
        }
    }

    // MARK: - API Key card

    private var keyCard: some View {
        VoceCard(padding: Space.m) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack {
                    Text(Copy.sectionKey)
                        .font(VoceTheme.FontStyle.labelStrong)
                        .foregroundStyle(VoceTheme.ink)
                    Spacer()
                    Text(draft.keySourceText)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack(spacing: Space.s) {
                    Group {
                        if draft.revealKey {
                            TextField(draft.keyPlaceholder, text: $draft.apiKeyInput)
                        } else {
                            SecureField(draft.keyPlaceholder, text: $draft.apiKeyInput)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(VoceTheme.FontStyle.mono)
                    .onChange(of: draft.apiKeyInput) { _, newValue in
                        if !newValue.isEmpty { draft.removeKeyRequested = false }
                    }

                    Button {
                        draft.revealKey.toggle()
                    } label: {
                        Image(systemName: draft.revealKey ? "eye.slash" : "eye")
                            .foregroundStyle(VoceTheme.muted)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help(draft.revealKey ? Copy.hideKey : Copy.revealKey)
                }

                HStack(spacing: Space.s) {
                    if draft.kind == .openRouter {
                        Button(Copy.onboardingCreateKey) {
                            NSWorkspace.shared.open(VoceLinks.keys)
                        }
                        .buttonStyle(VoceLinkButtonStyle())
                    }

                    Button(Copy.onboardingImport) {
                        draft.importKeyFromFile()
                    }
                    .buttonStyle(VoceLinkButtonStyle())

                    if showRemoveButton {
                        Button(Copy.removeKey) {
                            draft.requestRemoveKey()
                        }
                        .buttonStyle(VoceLinkButtonStyle(tint: VoceTheme.muted))
                    }

                    Spacer()

                    Button(draft.kind == .openRouter ? Copy.verifyKey : Copy.testConnection) {
                        draft.verifyConnection()
                    }
                    .buttonStyle(VoceButtonStyle(accent: false, compact: true))
                    .disabled(draft.isChecking)
                }

                if !draft.statusMessage.isEmpty {
                    Text(draft.statusMessage)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(draft.statusIsError ? VoceTheme.accentText : VoceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func labeledField(
        _ title: String,
        text: Binding<String>,
        placeholder: String,
        mono: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(VoceTheme.FontStyle.captionStrong)
                .foregroundStyle(VoceTheme.muted)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(mono ? VoceTheme.FontStyle.mono : VoceTheme.FontStyle.label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
