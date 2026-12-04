import Foundation

/// Validates API keys and provider endpoints for onboarding and Settings.
public enum KeyChecker {
    public struct Info: Sendable, Equatable {
        public var label: String?
        public var usage: Double?
        public var limit: Double?
        public var isFreeTier: Bool?
        public var detail: String?

        public init(
            label: String? = nil,
            usage: Double? = nil,
            limit: Double? = nil,
            isFreeTier: Bool? = nil,
            detail: String? = nil
        ) {
            self.label = label
            self.usage = usage
            self.limit = limit
            self.isFreeTier = isFreeTier
            self.detail = detail
        }

        /// Remaining credit when OpenRouter reports a limit; nil for unlimited/free keys.
        public var remaining: Double? {
            guard let limit, let usage else { return nil }
            return max(0, limit - usage)
        }
    }

    /// Validates an OpenRouter API key via `/api/v1/key`.
    public static func check(_ key: String, session: URLSession? = nil) async throws -> Info {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranscribeError.missingKey }

        var request = URLRequest(url: TranscriptionConfig.keyEndpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        request.setValue(TranscriptionConfig.appTitle, forHTTPHeaderField: "X-Title")
        request.setValue(TranscriptionConfig.referer, forHTTPHeaderField: "HTTP-Referer")
        request.timeoutInterval = TranscriptionConfig.keyTimeout

        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await (session ?? NetworkSession.shared).data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Log.error(.network, "key check network failure")
            throw TranscribeError.network
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        Log.info(.network, String(
            format: "key check status=%d in %.0fms",
            status, Date().timeIntervalSince(started) * 1000
        ))
        try ChatClient.validateHTTPStatus(status, data: data, response: response)
        return parse(data)
    }

    /// Validates any configured `ProviderProfile` (OpenRouter key check, Custom `/models`, or Azure Foundry chat ping).
    public static func check(
        profile: ProviderProfile,
        apiKey: String,
        session: URLSession? = nil
    ) async throws -> Info {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        switch profile.kind {
        case .openRouter:
            return try await check(trimmed, session: session)

        case .customOpenAI:
            guard profile.isEndpointConfigured else {
                throw TranscribeError.server(status: 400, message: "Invalid base URL")
            }
            if profile.requiresAPIKey && trimmed.isEmpty {
                throw TranscribeError.missingKey
            }
            let target = profile.modelsURL ?? profile.transcriptionURL
            var request = URLRequest(url: target)
            request.httpMethod = "GET"
            if !trimmed.isEmpty {
                request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
            }
            request.timeoutInterval = TranscriptionConfig.keyTimeout
            let (data, response) = try await perform(request, session: session)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            try ChatClient.validateHTTPStatus(status, data: data, response: response)
            return Info(label: profile.providerName, detail: profile.sttModelID)

        case .azureFoundry:
            guard !trimmed.isEmpty else { throw TranscribeError.missingKey }
            guard profile.isEndpointConfigured else {
                throw TranscribeError.server(status: 400, message: "Azure Speech URL is missing")
            }
            if profile.chatEndpoint != nil {
                _ = try await ChatClient.complete(
                    system: "Reply with OK.",
                    user: "OK",
                    profile: profile,
                    apiKey: trimmed,
                    maxTokens: 16,
                    timeout: TranscriptionConfig.keyTimeout,
                    session: session
                )
                return Info(label: profile.providerName, detail: "\(profile.sttModelID) + \(profile.chatModelID)")
            }
            return Info(label: profile.providerName, detail: profile.sttModelID)
        }
    }

    private static func perform(_ request: URLRequest, session: URLSession?) async throws -> (Data, URLResponse) {
        do {
            return try await (session ?? NetworkSession.shared).data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Log.error(.network, "provider check network failure")
            throw TranscribeError.network
        }
    }

    /// Tolerant parsing: unknown fields are ignored, missing ones stay nil.
    static func parse(_ data: Data) -> Info {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any] else {
            return Info()
        }
        return Info(
            label: payload["label"] as? String,
            usage: number(payload["usage"]),
            limit: number(payload["limit"]),
            isFreeTier: payload["is_free_tier"] as? Bool
        )
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }
}
