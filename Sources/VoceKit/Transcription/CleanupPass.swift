import Foundation

/// One chat call per transcript chunk that restores punctuation, casing and
/// paragraph breaks, and fixes the names and acronyms the model misheard — the same
/// job DaveAI's cleanup does. It never rewords: a polish is accepted only when the word
/// count stays within ±10%, at least 70% of the words survive, and no speaker label is
/// lost. Any failure — network, bad status, drift — returns that chunk untouched.
enum CleanupPass {
    /// Progress is reported as (chunk index, chunk count), both 1-based.
    typealias ChunkProgress = (Int, Int) -> Void

    /// How many glossary terms ride along in the prompt. The file can hold 2,000; sending
    /// all of them with every chunk would cost more than it fixes.
    static let maxGlossaryTerms = 200

    /// Terms are hints, not orders: the guard below still rejects a rewrite.
    static func systemPrompt(
        language: TranscriptionLanguage,
        speakerLabel: String,
        glossary: [String] = []
    ) -> String {
        let body: String
        switch language {
        case .english:
            body = "Restore punctuation, capitalization and paragraph breaks at every speaker change. Fix only obvious ASR mistakes in names and acronyms using the glossary below: change the spelling, do NOT reword anything else, do NOT normalize dialect, do NOT summarize, do NOT add facts. Keep every label in the form '\(speakerLabel) N:'. Reply with the transcript only."
        case .italian, .automatic:
            body = "Rimetti punteggiatura, maiuscole e capoversi a ogni cambio di parlante. Correggi solo gli errori ASR evidenti di nomi e sigle usando il glossario qui sotto: cambia la grafia, NON riformulare nient'altro, NON normalizzare il dialetto, NON riassumere, NON aggiungere fatti. Conserva ogni etichetta come '\(speakerLabel) N:'. Rispondi con la sola trascrizione."
        case .spanish:
            body = "Restaura la puntuación, las mayúsculas y los párrafos en cada cambio de hablante. Corrige solo errores ASR evidentes de nombres y siglas usando el glosario de abajo: cambia la grafía, NO reformules nada más, NO normalices el dialecto, NO resumas, NO añadas hechos. Conserva cada etiqueta como '\(speakerLabel) N:'. Responde solo con la transcripción."
        case .french:
            body = "Rétablis la ponctuation, les majuscules et les paragraphes à chaque changement d'intervenant. Corrige uniquement les erreurs ASR évidentes de noms et de sigles avec le glossaire ci-dessous : change l'orthographe, NE reformule rien d'autre, NE normalise pas le dialecte, NE résume pas, N'ajoute aucun fait. Conserve chaque étiquette sous la forme '\(speakerLabel) N:'. Réponds uniquement avec la transcription."
        case .german:
            body = "Stelle Zeichensetzung, Großschreibung und Absätze bei jedem Sprecherwechsel wieder her. Korrigiere nur offensichtliche ASR-Fehler bei Namen und Abkürzungen anhand des Glossars unten: ändere die Schreibweise, formuliere NICHTS anderes um, normalisiere keinen Dialekt, fasse nicht zusammen, erfinde keine Fakten. Behalte jede Kennzeichnung als '\(speakerLabel) N:'. Antworte nur mit dem Transkript."
        case .portuguese:
            body = "Restaura a pontuação, as maiúsculas e os parágrafos em cada mudança de falante. Corrige apenas erros ASR evidentes de nomes e siglas com o glossário abaixo: muda a grafia, NÃO reformules mais nada, NÃO normalizes o dialeto, NÃO resumas, NÃO acrescentes factos. Mantém cada etiqueta como '\(speakerLabel) N:'. Responde apenas com a transcrição."
        }
        guard !glossary.isEmpty else { return body }
        let terms = glossary.prefix(maxGlossaryTerms)
        return body + "\n\nGlossario / Glossary:\n" + terms.joined(separator: ", ")
    }

    static func polish(
        _ text: String,
        language: TranscriptionLanguage = .italian,
        speakerLabel: String = "Parlante",
        glossary: [String] = [],
        profile: ProviderProfile = VoceSettings.activeProvider,
        apiKey: String? = nil,
        session: URLSession? = nil,
        onProgress: ChunkProgress? = nil
    ) async -> String {
        guard profile.chatEndpoint != nil else { return text }
        let key = (apiKey ?? Secrets.apiKey(for: profile.kind))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.requiresAPIKey && key.isEmpty { return text }
        guard !text.isEmpty else { return text }

        let chunks = chunked(text, limit: TranscriptionConfig.cleanupChunkCharacters)
        Log.debug(.transcription, "cleanup provider=\(profile.kind.rawValue) chunks=\(chunks.count) chars=\(text.count) glossary=\(glossary.count)")

        var polished: [String] = []
        polished.reserveCapacity(chunks.count)
        for (index, chunk) in chunks.enumerated() {
            if Task.isCancelled { return text }
            onProgress?(index + 1, chunks.count)
            let result = await polishChunk(
                chunk,
                profile: profile,
                key: key,
                language: language,
                speakerLabel: speakerLabel,
                glossary: glossary,
                session: session
            )
            polished.append(result)
        }
        return polished.joined(separator: "\n\n")
    }

    /// Splits on paragraph boundaries, hard-wrapping a single huge paragraph.
    static func chunked(_ text: String, limit: Int) -> [String] {
        guard text.count > limit else { return [text] }

        var chunks: [String] = []
        var current = ""

        func flush() {
            let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { chunks.append(trimmed) }
            current = ""
        }

        for paragraph in text.components(separatedBy: "\n\n") {
            if paragraph.count > limit {
                flush()
                chunks.append(contentsOf: hardWrap(paragraph, limit: limit))
                continue
            }
            if current.isEmpty {
                current = paragraph
            } else if current.count + 2 + paragraph.count <= limit {
                current += "\n\n" + paragraph
            } else {
                flush()
                current = paragraph
            }
        }
        flush()
        return chunks.isEmpty ? [text] : chunks
    }

    private static func hardWrap(_ paragraph: String, limit: Int) -> [String] {
        var result: [String] = []
        var remaining = paragraph[...]
        while remaining.count > limit {
            let cut = remaining.index(remaining.startIndex, offsetBy: limit)
            let split = remaining[..<cut].lastIndex(where: \.isWhitespace) ?? cut
            let piece = String(remaining[..<split]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !piece.isEmpty { result.append(piece) }
            remaining = remaining[split...].drop(while: \.isWhitespace)
        }
        let tail = String(remaining).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { result.append(tail) }
        return result
    }

    /// A fixed 2,500-token budget truncates the reply on a full 12,000-character chunk,
    /// and a truncated reply fails the guard and is thrown away. Scale with the chunk.
    static func maxTokens(for text: String) -> Int {
        let estimated = Int(Double(text.count) / 3.5) + 800
        return min(max(estimated, 1200), 8000)
    }

    private static func polishChunk(
        _ text: String,
        profile: ProviderProfile,
        key: String,
        language: TranscriptionLanguage,
        speakerLabel: String,
        glossary: [String],
        session: URLSession?
    ) async -> String {
        do {
            let content = try await ChatClient.complete(
                system: systemPrompt(language: language, speakerLabel: speakerLabel, glossary: glossary),
                user: text,
                profile: profile,
                apiKey: key,
                temperature: 0,
                maxTokens: maxTokens(for: text),
                timeout: TranscriptionConfig.cleanupTimeout,
                session: session
            )
            guard acceptable(input: text, polished: content, speakerLabel: speakerLabel) else {
                Log.info(.transcription, "cleanup rejected: words drifted too far")
                return text
            }
            return content
        } catch {
            return text
        }
    }

    /// A polish is accepted only when the same words come back: no summary, no rewrite, no added facts.
    /// Substitutions are what a name fix looks like ("Yolanda" → "Jolanda"), and on a short note three of
    /// them are already a fifth of the text, so the bar is 70% of the words surviving with the same count.
    /// A summary drops most of the words and changes the count; a rewrite keeps none of them.
    private static func acceptable(input: String, polished: String, speakerLabel: String) -> Bool {
        let original = words(in: input)
        let revised = words(in: polished)
        guard !original.isEmpty, !revised.isEmpty else { return false }
        let biggest = max(original.count, revised.count)
        guard Double(abs(original.count - revised.count)) / Double(biggest) <= 0.10 else { return false }

        var remaining = Dictionary(original.map { ($0, 1) }, uniquingKeysWith: +)
        var common = 0
        for word in revised {
            if let count = remaining[word], count > 0 {
                remaining[word] = count - 1
                common += 1
            }
        }
        guard Double(common) / Double(biggest) >= 0.70 else { return false }
        return labels(in: input, speakerLabel: speakerLabel) == labels(in: polished, speakerLabel: speakerLabel)
    }

    private static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map {
            $0.lowercased().filter { $0.isLetter || $0.isNumber }
        }.filter { !$0.isEmpty }
    }

    /// How many speaker labels the text carries (case-insensitive).
    private static func labels(in text: String, speakerLabel: String) -> Int {
        let wanted = speakerLabel.lowercased()
        return words(in: text).filter { $0 == wanted }.count
    }
}
