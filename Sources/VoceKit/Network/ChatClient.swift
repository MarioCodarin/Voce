import Foundation

/// Shared OpenAI-compatible chat completion client used by CleanupPass, SummaryPass, and provider checks.
enum ChatClient {
    static func complete(
        system: String,
        user: String,
        profile: ProviderProfile,
        apiKey: String? = nil,
        temperature: Double = 0,
        maxTokens: Int = 2048,
        timeout: TimeInterval = TranscriptionConfig.cleanupTimeout,
        session: URLSession? = nil
    ) async throws -> String {
        guard let endpoint = profile.chatEndpoint else {
            throw TranscribeError.server(status: 400, message: "No chat model configured")
        }
        let key = (apiKey ?? Secrets.apiKey(for: profile.kind)).trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.requiresAPIKey && key.isEmpty {
            throw TranscribeError.missingKey
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if profile.kind == .openRouter {
            request.setValue(TranscriptionConfig.appTitle, forHTTPHeaderField: "X-Title")
            request.setValue(TranscriptionConfig.referer, forHTTPHeaderField: "HTTP-Referer")
        }
        request.timeoutInterval = timeout

        let messages: [[String: String]] = [
            ["role": "system", "content": system],
            ["role": "user", "content": user]
        ]

        var payload: [String: Any] = [
            "model": profile.chatModelID,
            "messages": messages
        ]
        if profile.supportsSamplingParameters {
            payload["temperature"] = temperature
            payload["max_tokens"] = maxTokens
        } else {
            // Reasoning models (e.g. gpt-6-luna on Azure AI Foundry) reject temperature and max_tokens.
            let effort = profile.reasoningEffort ?? "low"
            let margin = (effort == "high" || effort == "xhigh") ? 8000 : 1500
            payload["max_completion_tokens"] = maxTokens + margin
            if !effort.isEmpty {
                payload["reasoning_effort"] = effort
            }
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        do {
            return try await perform(request, session: session)
        } catch let error as TranscribeError {
            // A gateway that does not know `reasoning_effort` answers 400. One retry
            // without the field is cheaper than losing the polish entirely.
            guard payload["reasoning_effort"] != nil,
                  case .server(let status, _) = error,
                  status == 400 else {
                throw error
            }
            Log.warning(.network, "chat rejected reasoning_effort, retrying without it")
            payload.removeValue(forKey: "reasoning_effort")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            return try await perform(request, session: session)
        }
    }

    private static func perform(_ request: URLRequest, session: URLSession?) async throws -> String {
        let started = Date()
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await (session ?? NetworkSession.shared).data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            Log.error(.network, "chat network failure")
            throw TranscribeError.network
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        Log.info(.network, String(
            format: "chat status=%d in %.0fms",
            status, Date().timeIntervalSince(started) * 1000
        ))
        try validateHTTPStatus(status, data: data, response: response)

        guard let content = ChatBody.contentOf(data), !content.isEmpty else {
            throw TranscribeError.server(status: status, message: "Empty response")
        }
        return content
    }

    static func validateHTTPStatus(_ status: Int, data: Data, response: URLResponse) throws {
        switch status {
        case 200...299:
            return
        case 0:
            throw TranscribeError.network
        case 401, 403:
            throw TranscribeError.unauthorized
        case 402:
            throw TranscribeError.insufficientCredit
        case 408, 504:
            throw TranscribeError.timeout
        case 413:
            throw TranscribeError.tooLarge
        case 429:
            throw TranscribeError.rateLimited(retryAfter: OpenRouterClient.retryAfter(from: response))
        default:
            let message = extractErrorMessage(from: data) ?? "HTTP \(status)"
            throw TranscribeError.server(status: status, message: message)
        }
    }

    static func extractErrorMessage(from data: Data) -> String? {
        if let wrapped = try? JSONDecoder().decode(ErrorBody.self, from: data),
           !wrapped.error.message.isEmpty {
            return wrapped.error.message
        }
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let message = root["message"] as? String, !message.isEmpty { return message }
            if let error = root["error"] as? [String: Any], let message = error["message"] as? String, !message.isEmpty {
                return message
            }
        }
        return nil
    }

    private struct ChatBody: Decodable {
        var choices: [Choice]?
        struct Choice: Decodable { var message: Message? }
        struct Message: Decodable { var content: String? }

        static func contentOf(_ data: Data) -> String? {
            guard let body = try? JSONDecoder().decode(ChatBody.self, from: data),
                  let content = body.choices?.first?.message?.content?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !content.isEmpty else {
                return nil
            }
            return content
        }
    }

    private struct ErrorBody: Decodable {
        struct Payload: Decodable { let message: String }
        let error: Payload
    }
}
