import Foundation

/// Provider-aware audio transcription client supporting OpenRouter, Custom OpenAI-compatible,
/// and Azure Speech (`transcriptions:transcribe`) backends.
struct OpenRouterClient: Sendable {
    private let apiKey: String
    private let session: URLSession
    private let retryDelay: Duration
    private let profile: ProviderProfile
    private let glossaryTerms: [String]
    private let language: TranscriptionLanguage

    init(
        apiKey: String? = nil,
        session: URLSession? = nil,
        retryDelay: Duration = .seconds(2),
        model: TranscriptionModel = VoceSettings.model,
        glossaryTerms: [String] = [],
        language: TranscriptionLanguage = VoceSettings.language
    ) {
        self.init(
            profile: .openRouter(model: model),
            apiKey: apiKey,
            session: session,
            retryDelay: retryDelay,
            glossaryTerms: glossaryTerms,
            language: language
        )
    }

    init(
        profile: ProviderProfile,
        apiKey: String? = nil,
        session: URLSession? = nil,
        retryDelay: Duration = .seconds(2),
        glossaryTerms: [String] = [],
        language: TranscriptionLanguage = VoceSettings.language
    ) {
        self.profile = profile
        self.apiKey = (apiKey ?? Secrets.apiKey(for: profile.kind))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.session = session ?? NetworkSession.shared
        self.retryDelay = retryDelay
        self.glossaryTerms = glossaryTerms
        self.language = language
    }

    /// Fails fast when credentials or endpoint are missing, before any audio work is done.
    func validateKey() throws {
        guard profile.isEndpointConfigured else {
            throw TranscribeError.server(status: 400, message: "Provider endpoint is not configured")
        }
        if profile.requiresAPIKey && apiKey.isEmpty {
            throw TranscribeError.missingKey
        }
    }

    /// Transcribes one audio file, retrying transient failures with exponential backoff.
    func transcribe(_ fileURL: URL, onRetry: (@Sendable (Int) -> Void)? = nil) async throws -> [TranscriptSegment] {
        var attempt = 1
        while true {
            do {
                return try await send(fileURL)
            } catch let error as TranscribeError where error.isRetryable && attempt < TranscriptionConfig.maxAttempts {
                var delay = retryDelay * (1 << (attempt - 1))
                if case .rateLimited(let after) = error, let after {
                    delay = max(delay, .seconds(min(after, 120)))
                }
                Log.warning(.network, "retry \(attempt + 1)/\(TranscriptionConfig.maxAttempts) reason=\(error.logDescription) delay=\(delay)")
                onRetry?(attempt + 1)
                try await Task.sleep(for: delay)
                attempt += 1
            }
        }
    }

    private func send(_ fileURL: URL) async throws -> [TranscriptSegment] {
        try validateKey()
        let bodyURL = TempFiles.url(extension: "body")
        defer { TempFiles.remove(bodyURL) }

        let writeStart = Date()
        let contentType: String
        switch profile.kind {
        case .openRouter:
            contentType = try TranscriptionRequest.write(
                audio: fileURL,
                terms: glossaryTerms,
                model: profile.openRouterModel ?? .maiTranscribe25,
                language: language,
                to: bodyURL
            )
        case .customOpenAI:
            contentType = try TranscriptionRequest.writeCustomOpenAI(
                audio: fileURL,
                terms: glossaryTerms,
                modelID: profile.sttModelID,
                language: language,
                to: bodyURL
            )
        case .azureFoundry:
            contentType = try TranscriptionRequest.writeAzureSpeech(
                audio: fileURL,
                terms: glossaryTerms,
                modelID: profile.sttModelID,
                language: language,
                to: bodyURL
            )
        }

        let bodyBytes = TempFiles.size(of: bodyURL)
        Log.debug(.network, String(
            format: "body provider=%@ %@ bytes=%d in %.0fms",
            profile.kind.rawValue,
            contentType.hasPrefix("application/json") ? "json" : "multipart",
            bodyBytes,
            Date().timeIntervalSince(writeStart) * 1000
        ))

        var request = URLRequest(url: profile.transcriptionURL)
        request.httpMethod = "POST"
        switch profile.kind {
        case .openRouter:
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue(TranscriptionConfig.appTitle, forHTTPHeaderField: "X-Title")
            request.setValue(TranscriptionConfig.referer, forHTTPHeaderField: "HTTP-Referer")
        case .customOpenAI:
            if !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
        case .azureFoundry:
            request.setValue(apiKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        }
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = TranscriptionConfig.requestTimeout

        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.upload(for: request, fromFile: bodyURL)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Log.error(.network, "upload failed after \(Int(Date().timeIntervalSince(started) * 1000))ms")
            throw TranscribeError.network
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        Log.info(.network, String(
            format: "upload provider=%@ status=%d body=%dB in %.0fms",
            profile.kind.rawValue, status, data.count, Date().timeIntervalSince(started) * 1000
        ))
        return try Self.parse(data: data, response: response, kind: profile.kind)
    }

    /// Maps an HTTP response to transcript segments or a `TranscribeError`.
    /// Tolerant by design: unknown fields are ignored, missing speaker/start
    /// degrade to untagged/zero, segments without text are skipped.
    static func parse(data: Data, response: URLResponse, kind: ProviderKind = .openRouter) throws -> [TranscriptSegment] {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        try ChatClient.validateHTTPStatus(status, data: data, response: response)

        if kind == .azureFoundry {
            if let segments = parseAzureSpeech(data: data) {
                return segments
            }
        }

        if let verbose = try? JSONDecoder().decode(VerboseBody.self, from: data),
           let segments = verbose.segments {
            return segments.compactMap { wire -> TranscriptSegment? in
                guard let text = wire.text, !text.isEmpty else { return nil }
                return TranscriptSegment(speaker: wire.speaker?.index, text: text, start: wire.start ?? 0)
            }
        }

        if let parsed = try? JSONDecoder().decode(TranscriptBody.self, from: data) {
            return [TranscriptSegment(speaker: nil, text: parsed.text, start: 0)]
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return [TranscriptSegment(speaker: nil, text: text, start: 0)]
        }
        throw TranscribeError.emptyTranscript
    }

    private static func parseAzureSpeech(data: Data) -> [TranscriptSegment]? {
        guard let body = try? JSONDecoder().decode(AzureSpeechBody.self, from: data) else { return nil }
        if let phrases = body.phrases, !phrases.isEmpty {
            let mapped = phrases.compactMap { phrase -> TranscriptSegment? in
                let text = (phrase.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return nil }
                let startSeconds = (phrase.offsetMilliseconds ?? 0) / 1000.0
                return TranscriptSegment(speaker: phrase.speaker?.index, text: text, start: startSeconds)
            }
            if !mapped.isEmpty { return mapped }
        }
        if let combined = body.combinedPhrases, !combined.isEmpty {
            let joined = combined.compactMap(\.text)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            if !joined.isEmpty {
                return [TranscriptSegment(speaker: nil, text: joined, start: 0)]
            }
        }
        return nil
    }

    /// Whether a key works. The onboarding screen calls this without starting a transcription.
    static func checkKey(_ key: String, session: URLSession? = nil) async throws -> KeyChecker.Info {
        try await KeyChecker.check(key, session: session)
    }

    /// `Retry-After` may be seconds or an HTTP date. Values are clamped by the caller.
    static func retryAfter(from response: URLResponse) -> TimeInterval? {
        guard let http = response as? HTTPURLResponse,
              let raw = http.value(forHTTPHeaderField: "Retry-After")?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        if let seconds = TimeInterval(raw) { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSinceNow)
    }

    private enum SpeakerValue: Decodable {
        case int(Int)
        case string(String)

        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            if let index = try? single.decode(Int.self) {
                self = .int(index)
            } else {
                self = .string((try? single.decode(String.self)) ?? "")
            }
        }

        var index: Int? {
            switch self {
            case .int(let value): value
            case .string(let label): TranscriptSegment.speakerIndex(from: label)
            }
        }
    }

    private struct VerboseBody: Decodable {
        var segments: [WireSegment]?

        struct WireSegment: Decodable {
            var text: String?
            var start: Double?
            var speaker: SpeakerValue?
        }
    }

    private struct AzureSpeechBody: Decodable {
        var combinedPhrases: [CombinedPhrase]?
        var phrases: [Phrase]?

        struct CombinedPhrase: Decodable {
            var text: String?
        }

        struct Phrase: Decodable {
            var text: String?
            var offsetMilliseconds: Double?
            var speaker: SpeakerValue?
        }
    }

    private struct TranscriptBody: Decodable {
        let text: String
    }
}
