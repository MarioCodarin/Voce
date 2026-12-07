import Foundation
import Testing
@testable import VoceKit

private final class ProviderStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var canned: (status: Int, body: Data) = (200, Data())
    nonisolated(unsafe) private static var capturedBody: Data?
    nonisolated(unsafe) private static var capturedHeaders: [String: String] = [:]
    nonisolated(unsafe) private static var capturedURL: URL?
    private static let lock = NSLock()

    static func reset(status: Int, body: Data) {
        lock.withLock {
            canned = (status, body)
            capturedBody = nil
            capturedHeaders = [:]
            capturedURL = nil
        }
    }

    static var lastBody: Data? { lock.withLock { capturedBody } }
    static var lastHeaders: [String: String] { lock.withLock { capturedHeaders } }
    static var lastURL: URL? { lock.withLock { capturedURL } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let canned = Self.lock.withLock { Self.canned }
        let bodyData: Data?
        if let body = request.httpBody {
            bodyData = body
        } else if let stream = request.httpBodyStream {
            bodyData = Data(reading: stream)
        } else {
            bodyData = nil
        }
        Self.lock.withLock {
            Self.capturedBody = bodyData
            Self.capturedHeaders = request.allHTTPHeaderFields ?? [:]
            Self.capturedURL = request.url
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: canned.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: canned.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private extension Data {
    init(reading stream: InputStream) {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        self = data
    }
}

@Suite(.serialized)
struct ProviderTests {
    private func stubSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ProviderStub.self]
        return URLSession(configuration: config)
    }

    @Test func customOpenAIProfileBuildsExpectedURLs() {
        let cfg = CustomOpenAIConfig(
            displayName: "Local Whisper",
            baseURLString: "http://localhost:8080/v1/",
            sttModelID: "whisper-large-v3",
            chatModelID: "",
            requiresAPIKey: false
        )
        let profile = ProviderProfile.customOpenAI(cfg)
        #expect(profile.transcriptionURL.absoluteString == "http://localhost:8080/v1/audio/transcriptions")
        #expect(profile.chatEndpoint == nil)
        #expect(profile.requiresAPIKey == false)
        #expect(Secrets.hasCredentials(for: profile) == true)
    }

    @Test func azureFoundryProfileDetectsReasoningModel() {
        let cfg = AzureFoundryConfig(
            displayName: "Azure",
            speechURLString: "https://example.cognitiveservices.azure.com",
            chatBaseURLString: "https://example.services.ai.azure.com/openai/v1/",
            sttModelID: "mai-transcribe-2.5",
            chatModelID: "gpt-6-luna",
            supportsSamplingParameters: false,
            reasoningEffort: "high"
        )
        let profile = ProviderProfile.azureFoundry(cfg)
        #expect(profile.transcriptionURL.absoluteString == "https://example.cognitiveservices.azure.com/speechtotext/transcriptions:transcribe?api-version=2025-10-15")
        #expect(profile.chatEndpoint?.absoluteString == "https://example.services.ai.azure.com/openai/v1/chat/completions")
        #expect(profile.supportsSamplingParameters == false)
        #expect(profile.sttModelID == "mai-transcribe-2.5")
    }

    @Test func azureChatOmitsTemperatureAndUsesMaxCompletionTokens() async throws {
        ProviderStub.reset(
            status: 200,
            body: try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "OK"]]]])
        )
        let profile = ProviderProfile.azureFoundry(AzureFoundryConfig(
            speechURLString: "https://example.cognitiveservices.azure.com/speechtotext/transcriptions:transcribe?api-version=2025-10-15",
            chatBaseURLString: "https://example.services.ai.azure.com/openai/v1",
            sttModelID: "mai-transcribe-2.5",
            chatModelID: "gpt-6-luna",
            supportsSamplingParameters: false,
            reasoningEffort: "low"
        ))
        let reply = try await ChatClient.complete(
            system: "Sys",
            user: "Usr",
            profile: profile,
            apiKey: "azure-test-key",
            temperature: 0.2,
            maxTokens: 1000,
            session: stubSession()
        )
        #expect(reply == "OK")
        let body = try #require(ProviderStub.lastBody)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["temperature"] == nil)
        #expect(json["max_tokens"] == nil)
        #expect((json["max_completion_tokens"] as? Int) == 2500)
        #expect(json["reasoning_effort"] as? String == "low")
        #expect(json["model"] as? String == "gpt-6-luna")
    }

    @Test func customOpenAIMultipartRequestIncludesModelAndPrompt() throws {
        let dir = FileManager.default.temporaryDirectory
        let audio = dir.appendingPathComponent("custom-\(UUID().uuidString).mp3")
        let body = dir.appendingPathComponent("custom-\(UUID().uuidString).body")
        defer {
            try? FileManager.default.removeItem(at: audio)
            try? FileManager.default.removeItem(at: body)
        }
        try Data("AUDIO".utf8).write(to: audio)

        let contentType = try TranscriptionRequest.writeCustomOpenAI(
            audio: audio,
            terms: ["ESN", "Modena"],
            modelID: "whisper-1",
            language: .italian,
            to: body
        )
        let text = try #require(String(data: Data(contentsOf: body), encoding: .utf8))
        #expect(contentType.hasPrefix("multipart/form-data"))
        #expect(text.contains("name=\"model\"\r\n\r\nwhisper-1\r\n"))
        #expect(text.contains("name=\"prompt\"\r\n\r\nESN, Modena\r\n"))
        #expect(text.contains("name=\"file\";"))
    }

    @Test func azureSpeechRequestAndResponseParsing() throws {
        let dir = FileManager.default.temporaryDirectory
        let audio = dir.appendingPathComponent("azure-\(UUID().uuidString).mp3")
        let body = dir.appendingPathComponent("azure-\(UUID().uuidString).body")
        defer {
            try? FileManager.default.removeItem(at: audio)
            try? FileManager.default.removeItem(at: body)
        }
        try Data("AUDIO".utf8).write(to: audio)

        _ = try TranscriptionRequest.writeAzureSpeech(
            audio: audio,
            terms: ["ESN MoRe", "OdG"],
            modelID: "mai-transcribe-2.5",
            language: .italian,
            to: body
        )
        let multipartText = try #require(String(data: Data(contentsOf: body), encoding: .utf8))
        #expect(multipartText.contains("name=\"audio\";"))
        #expect(multipartText.contains("mai-transcribe-2.5"))
        #expect(multipartText.contains("\"locales\":[\"it\"]"))
        #expect(multipartText.contains("\"diarization\":{\"enabled\":true}"))
        #expect(multipartText.contains("\"phraseList\":{\"phrases\":[\"ESN MoRe\",\"OdG\"]}"))

        let response = HTTPURLResponse(
            url: URL(string: "https://example.cognitiveservices.azure.com")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        let phraseJSON = Data(#"{"phrases":[{"text":"Ciao","offsetMilliseconds":1500,"speaker":1},{"text":"Tutti","offsetMilliseconds":3000,"speaker":2}],"combinedPhrases":[{"text":"Ciao Tutti"}]}"#.utf8)
        let segments = try OpenRouterClient.parse(data: phraseJSON, response: response, kind: .azureFoundry)
        #expect(segments.count == 2)
        #expect(segments[0] == TranscriptSegment(speaker: 1, text: "Ciao", start: 1.5))
        #expect(segments[1] == TranscriptSegment(speaker: 2, text: "Tutti", start: 3.0))

        let fallbackJSON = Data(#"{"combinedPhrases":[{"text":"Solo testo"}]}"#.utf8)
        let fallback = try OpenRouterClient.parse(data: fallbackJSON, response: response, kind: .azureFoundry)
        #expect(fallback == [TranscriptSegment(speaker: nil, text: "Solo testo", start: 0)])
    }

    @Test func cliParsesCustomAndAzureProviders() throws {
        let parsed = try #require(try CLIArguments.parse([
            "--transcribe", "/tmp/a.m4a", "--provider", "azure", "--model", "mai-transcribe-2.5"
        ]))
        guard case .transcribe(let args) = parsed else {
            Issue.record("expected transcribe")
            return
        }
        #expect(args.provider == .azureFoundry)
        #expect(args.customModelID == "mai-transcribe-2.5")
    }
}
