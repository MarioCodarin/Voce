import Foundation

/// Builds upload bodies on disk for OpenRouter, Custom OpenAI-compatible, and Azure Speech endpoints.
enum TranscriptionRequest {
    /// Writes an OpenRouter transcription body and returns the Content-Type to send with it.
    static func write(
        audio fileURL: URL,
        terms: [String],
        model: TranscriptionModel,
        language: TranscriptionLanguage,
        to destination: URL
    ) throws -> String {
        let options = model.providerOptions(glossaryTerms: terms)
        let needsJSON = model.wantsVerboseJSON || !terms.isEmpty || !options.isEmpty

        guard needsJSON else {
            let multipart = MultipartBody()
            var fields: [(name: String, value: String)] = [("model", model.rawValue)]
            if let code = language.requestValue { fields.append(("language", code)) }
            try multipart.write(fields: fields, file: fileURL, to: destination)
            return multipart.contentType
        }

        var header = "{\"model\":\"\(escaped(model.rawValue))\","
        if let code = language.requestValue {
            header += "\"language\":\"\(escaped(code))\","
        }
        header += "\"input_audio\":{\"data\":\""

        var footer = "\",\"format\":\"\(format(for: fileURL))\"}"
        if model.wantsVerboseJSON {
            footer += ",\"response_format\":\"verbose_json\",\"timestamp_granularities\":[\"word\"]"
        }
        if !options.isEmpty {
            let optionsData = try JSONSerialization.data(withJSONObject: ["options": options])
            footer += ",\"provider\":\(String(decoding: optionsData, as: UTF8.self))"
        }
        footer += "}"

        try writeStreamingJSON(header: header, audio: fileURL, footer: footer, to: destination)
        return "application/json"
    }

    /// Writes a standard OpenAI-compatible `multipart/form-data` transcription request.
    static func writeCustomOpenAI(
        audio fileURL: URL,
        terms: [String],
        modelID: String,
        language: TranscriptionLanguage,
        to destination: URL
    ) throws -> String {
        let multipart = MultipartBody()
        var fields: [(name: String, value: String)] = [
            ("model", modelID),
            ("response_format", "verbose_json")
        ]
        if let code = language.requestValue {
            fields.append(("language", code))
        }
        if !terms.isEmpty {
            fields.append(("prompt", terms.joined(separator: ", ")))
        }
        try multipart.write(fields: fields, file: fileURL, fileFieldName: "file", to: destination)
        return multipart.contentType
    }

    /// Writes an Azure Speech `transcriptions:transcribe` multipart request (`audio` + `definition`).
    /// MAI-Transcribe 2.5 takes the glossary as `phraseList` (up to 10,000 terms) and labels
    /// speakers when `diarization` is on, so the Azure path gets the same hints as OpenRouter.
    static func writeAzureSpeech(
        audio fileURL: URL,
        terms: [String],
        modelID: String,
        language: TranscriptionLanguage,
        to destination: URL
    ) throws -> String {
        var definition: [String: Any] = [
            "enhancedMode": [
                "enabled": true,
                "model": modelID
            ],
            "diarization": ["enabled": true]
        ]
        if let code = language.requestValue {
            definition["locales"] = [code]
        }
        if !terms.isEmpty {
            definition["phraseList"] = ["phrases": terms]
        }
        let definitionData = try JSONSerialization.data(withJSONObject: definition)
        let definitionJSON = String(decoding: definitionData, as: UTF8.self)

        let multipart = MultipartBody()
        try multipart.write(
            fields: [("definition", definitionJSON)],
            file: fileURL,
            fileFieldName: "audio",
            to: destination
        )
        return multipart.contentType
    }

    /// OpenRouter's `input_audio.format` token for a container extension.
    static func format(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "mp3": "mp3"
        case "wav": "wav"
        case "flac": "flac"
        case "ogg": "ogg"
        case "opus": "opus"
        case "webm": "webm"
        case "aac": "aac"
        case "m4a", "mp4": "m4a"
        default: "mp3"
        }
    }

    // MARK: - Streaming writer

    /// 192 KiB is a multiple of 3, so every base64 block is independent and has no padding.
    private static let blockSize = 192 * 1024

    private static func writeStreamingJSON(header: String, audio: URL, footer: String, to destination: URL) throws {
        let manager = FileManager.default
        manager.createFile(
            atPath: destination.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        )
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        try output.write(contentsOf: Data(header.utf8))

        let input = try FileHandle(forReadingFrom: audio)
        defer { try? input.close() }
        while let block = try input.read(upToCount: blockSize), !block.isEmpty {
            try output.write(contentsOf: Data(block.base64EncodedString().utf8))
        }

        try output.write(contentsOf: Data(footer.utf8))
    }

    /// Minimal JSON string escaping for controlled values (model id, language, format).
    private static func escaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
