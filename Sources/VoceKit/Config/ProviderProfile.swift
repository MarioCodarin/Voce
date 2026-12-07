import Foundation

/// Supported transcription and AI backend types.
public enum ProviderKind: String, CaseIterable, Sendable, Codable {
    case openRouter
    case customOpenAI
    case azureFoundry

    public func displayName(for interface: InterfaceLanguage) -> String {
        let language = interface.resolved
        switch self {
        case .openRouter:
            return "OpenRouter"
        case .customOpenAI:
            switch language {
            case .italian: return "Provider personalizzato (OpenAI)"
            case .spanish: return "Proveedor personalizado (OpenAI)"
            case .french: return "Fournisseur personnalisé (OpenAI)"
            case .german: return "Benutzerdefiniert (OpenAI)"
            case .portuguese: return "Fornecedor personalizado (OpenAI)"
            default: return "Custom (OpenAI-Compatible)"
            }
        case .azureFoundry:
            return "Azure AI Foundry"
        }
    }
}

/// User-configured OpenAI-compatible endpoint (OpenAI, Groq, Together, local Whisper, etc.).
public struct CustomOpenAIConfig: Codable, Equatable, Sendable {
    public var displayName: String
    public var baseURLString: String
    public var sttModelID: String
    public var chatModelID: String
    public var requiresAPIKey: Bool
    public var supportsSamplingParameters: Bool
    public var chunkSeconds: Double
    public var overlapSeconds: Double

    public static let `default` = CustomOpenAIConfig(
        displayName: "Custom OpenAI",
        baseURLString: "https://api.openai.com/v1",
        sttModelID: "whisper-1",
        chatModelID: "gpt-4o-mini",
        requiresAPIKey: true,
        supportsSamplingParameters: true,
        chunkSeconds: 300,
        overlapSeconds: 3
    )

    public init(
        displayName: String = CustomOpenAIConfig.default.displayName,
        baseURLString: String = CustomOpenAIConfig.default.baseURLString,
        sttModelID: String = CustomOpenAIConfig.default.sttModelID,
        chatModelID: String = CustomOpenAIConfig.default.chatModelID,
        requiresAPIKey: Bool = true,
        supportsSamplingParameters: Bool = true,
        chunkSeconds: Double = 300,
        overlapSeconds: Double = 3
    ) {
        self.displayName = displayName
        self.baseURLString = baseURLString
        self.sttModelID = sttModelID
        self.chatModelID = chatModelID
        self.requiresAPIKey = requiresAPIKey
        self.supportsSamplingParameters = supportsSamplingParameters
        self.chunkSeconds = chunkSeconds
        self.overlapSeconds = overlapSeconds
    }
}

/// User-configured Azure Speech + Azure AI Foundry chat endpoints.
public struct AzureFoundryConfig: Codable, Equatable, Sendable {
    public var displayName: String
    public var speechURLString: String
    public var chatBaseURLString: String
    public var sttModelID: String
    public var chatModelID: String
    public var supportsSamplingParameters: Bool
    public var reasoningEffort: String
    public var chunkSeconds: Double
    public var overlapSeconds: Double

    public static let `default` = AzureFoundryConfig(
        displayName: "Azure AI Foundry",
        speechURLString: "",
        chatBaseURLString: "",
        sttModelID: "mai-transcribe-2.5",
        chatModelID: "gpt-6-luna",
        supportsSamplingParameters: false,
        reasoningEffort: "low",
        chunkSeconds: 600,
        overlapSeconds: 3
    )

    /// The model id shipped before MAI-Transcribe 2.5. Stored configs that still
    /// carry it are upgraded once when read.
    public static let legacyDefaultSTTModel = "mai-transcribe-2"

    public init(
        displayName: String = AzureFoundryConfig.default.displayName,
        speechURLString: String = "",
        chatBaseURLString: String = "",
        sttModelID: String = "mai-transcribe-2.5",
        chatModelID: String = "gpt-6-luna",
        supportsSamplingParameters: Bool = false,
        reasoningEffort: String = "low",
        chunkSeconds: Double = 600,
        overlapSeconds: Double = 3
    ) {
        self.displayName = displayName
        self.speechURLString = speechURLString
        self.chatBaseURLString = chatBaseURLString
        self.sttModelID = sttModelID
        self.chatModelID = chatModelID
        self.supportsSamplingParameters = supportsSamplingParameters
        self.reasoningEffort = reasoningEffort
        self.chunkSeconds = chunkSeconds
        self.overlapSeconds = overlapSeconds
    }
}

/// Resolved, immutable snapshot of the active provider for a transcription, cleanup, or summary pass.
public struct ProviderProfile: Sendable, Equatable {
    public let kind: ProviderKind
    public let providerName: String
    public let transcriptionURL: URL
    public let chatBaseURL: URL?
    public let modelsURL: URL?
    public let sttModelID: String
    public let sttDisplayName: String
    public let chatModelID: String
    public let openRouterModel: TranscriptionModel?
    public let chunkSeconds: Double
    public let overlapSeconds: Double
    public let requiresAPIKey: Bool
    public let supportsSamplingParameters: Bool
    public let reasoningEffort: String?

    public init(
        kind: ProviderKind,
        providerName: String,
        transcriptionURL: URL,
        chatBaseURL: URL?,
        modelsURL: URL? = nil,
        sttModelID: String,
        sttDisplayName: String,
        chatModelID: String,
        openRouterModel: TranscriptionModel? = nil,
        chunkSeconds: Double = 300,
        overlapSeconds: Double = 3,
        requiresAPIKey: Bool = true,
        supportsSamplingParameters: Bool = true,
        reasoningEffort: String? = nil
    ) {
        self.kind = kind
        self.providerName = providerName
        self.transcriptionURL = transcriptionURL
        self.chatBaseURL = chatBaseURL
        self.modelsURL = modelsURL
        self.sttModelID = sttModelID
        self.sttDisplayName = sttDisplayName
        self.chatModelID = chatModelID
        self.openRouterModel = openRouterModel
        self.chunkSeconds = max(30, chunkSeconds)
        self.overlapSeconds = max(0, min(overlapSeconds, 15))
        self.requiresAPIKey = requiresAPIKey
        self.supportsSamplingParameters = supportsSamplingParameters
        self.reasoningEffort = reasoningEffort
    }

    public static func openRouter(model: TranscriptionModel = VoceSettings.model) -> ProviderProfile {
        let chatModel = TranscriptionConfig.cleanupModel
        let reasoning = isReasoningModel(chatModel)
        return ProviderProfile(
            kind: .openRouter,
            providerName: "OpenRouter",
            transcriptionURL: TranscriptionConfig.endpoint,
            chatBaseURL: URL(string: "https://openrouter.ai/api/v1")!,
            modelsURL: nil,
            sttModelID: model.rawValue,
            sttDisplayName: model.displayName,
            chatModelID: chatModel,
            openRouterModel: model,
            chunkSeconds: model.chunkSeconds,
            overlapSeconds: model.overlapSeconds,
            requiresAPIKey: true,
            supportsSamplingParameters: !reasoning,
            reasoningEffort: reasoning ? "low" : nil
        )
    }

    public static func customOpenAI(_ config: CustomOpenAIConfig) -> ProviderProfile {
        let base = normalizedBaseURL(config.baseURLString, fallback: "https://api.openai.com/v1")
        let transcriptionURL = appendPathIfMissing(base, suffix: "/audio/transcriptions")
        let chatBase = strippingSuffix(base, suffix: "/audio/transcriptions")
        let sttModel = config.sttModelID.trimmedOrFallback("whisper-1")
        let chatModel = config.chatModelID.trimmedOrFallback("")
        let name = config.displayName.trimmedOrFallback("Custom OpenAI")
        return ProviderProfile(
            kind: .customOpenAI,
            providerName: name,
            transcriptionURL: transcriptionURL,
            chatBaseURL: chatModel.isEmpty ? nil : chatBase,
            modelsURL: chatBase.appendingPathComponent("models"),
            sttModelID: sttModel,
            sttDisplayName: sttModel,
            chatModelID: chatModel,
            openRouterModel: nil,
            chunkSeconds: config.chunkSeconds,
            overlapSeconds: config.overlapSeconds,
            requiresAPIKey: config.requiresAPIKey,
            supportsSamplingParameters: config.supportsSamplingParameters && !isReasoningModel(chatModel),
            reasoningEffort: isReasoningModel(chatModel) ? "low" : nil
        )
    }

    public static func azureFoundry(_ config: AzureFoundryConfig) -> ProviderProfile {
        let speechURL = resolvedAzureSpeechURL(config.speechURLString)
        let chatBase: URL? = {
            let trimmed = config.chatBaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let url = URL(string: trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
                return nil
            }
            return url
        }()
        let sttModel = config.sttModelID.trimmedOrFallback("mai-transcribe-2.5")
        let chatModel = config.chatModelID.trimmedOrFallback("gpt-6-luna")
        let name = config.displayName.trimmedOrFallback("Azure AI Foundry")
        let useReasoning = !config.supportsSamplingParameters || isReasoningModel(chatModel)
        return ProviderProfile(
            kind: .azureFoundry,
            providerName: name,
            transcriptionURL: speechURL,
            chatBaseURL: chatBase,
            modelsURL: nil,
            sttModelID: sttModel,
            sttDisplayName: sttModel,
            chatModelID: chatModel,
            openRouterModel: nil,
            chunkSeconds: config.chunkSeconds,
            overlapSeconds: config.overlapSeconds,
            requiresAPIKey: true,
            supportsSamplingParameters: !useReasoning,
            reasoningEffort: useReasoning ? config.reasoningEffort.trimmedOrFallback("low") : nil
        )
    }

    /// True if all required endpoints (and chat model for summaries) are configured.
    public var isEndpointConfigured: Bool {
        switch kind {
        case .openRouter:
            return true
        case .customOpenAI:
            return transcriptionURL.scheme?.hasPrefix("http") == true && !sttModelID.isEmpty
        case .azureFoundry:
            return transcriptionURL.host != nil && !transcriptionURL.absoluteString.contains("placeholder.invalid") && !sttModelID.isEmpty
        }
    }

    public var chatEndpoint: URL? {
        guard let chatBaseURL, !chatModelID.isEmpty else { return nil }
        if chatBaseURL.path.hasSuffix("/chat/completions") { return chatBaseURL }
        return chatBaseURL.appendingPathComponent("chat/completions")
    }

    /// Best-effort heuristic for OpenAI/Azure reasoning models that disallow temperature.
    public static func isReasoningModel(_ modelID: String) -> Bool {
        let lower = modelID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.contains("gpt-6")
            || lower.hasPrefix("o1")
            || lower.hasPrefix("o3")
            || lower.hasPrefix("o4")
            || lower.contains("/o1")
            || lower.contains("/o3")
            || lower.contains("/o4")
    }
}

// MARK: - URL helpers

private extension ProviderProfile {
    static func normalizedBaseURL(_ raw: String, fallback: String) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true {
            return url
        }
        return URL(string: fallback)!
    }

    static func appendPathIfMissing(_ url: URL, suffix: String) -> URL {
        if url.path.hasSuffix(suffix) { return url }
        let base = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: base + suffix) ?? url
    }

    static func strippingSuffix(_ url: URL, suffix: String) -> URL {
        let abs = url.absoluteString
        guard abs.hasSuffix(suffix) else { return url }
        let stripped = String(abs.dropLast(suffix.count))
        return URL(string: stripped) ?? url
    }

    static func resolvedAzureSpeechURL(_ raw: String) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true else {
            return URL(string: "https://placeholder.invalid/speechtotext/transcriptions:transcribe?api-version=2025-10-15")!
        }
        if url.path.contains("transcriptions:transcribe") {
            return url
        }
        let base = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(base)/speechtotext/transcriptions:transcribe?api-version=2025-10-15") ?? url
    }
}

private extension String {
    func trimmedOrFallback(_ fallback: String) -> String {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
