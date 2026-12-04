import Foundation

/// Optional meeting summary and action items. One chat call, clearly separate from the
/// verbatim transcript; the prompt forbids inventing names, owners, dates or decisions.
public enum SummaryPass {
    public static func summarize(
        text: String,
        language: TranscriptionLanguage,
        profile: ProviderProfile = VoceSettings.activeProvider,
        apiKey: String? = nil,
        session: URLSession? = nil
    ) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranscribeError.emptyTranscript
        }
        let content = try await ChatClient.complete(
            system: systemPrompt(for: language),
            user: text,
            profile: profile,
            apiKey: apiKey,
            temperature: 0.2,
            maxTokens: 2048,
            timeout: TranscriptionConfig.cleanupTimeout + 60,
            session: session
        )
        Log.info(.transcription, "summary provider=\(profile.kind.rawValue) chars=\(content.count)")
        return content
    }

    static func systemPrompt(for language: TranscriptionLanguage) -> String {
        switch language {
        case .english:
            return "You summarize meetings. Reply in English with Markdown sections: 'Summary' (5-8 bullets), 'Decisions', and 'Action items' with owner and due date only when stated. Never invent facts, names, owners or dates; omit a section when there is no evidence. Keep it concise."
        case .italian:
            return "Riassumi riunioni. Rispondi in italiano con sezioni Markdown: 'Riassunto' (5-8 punti), 'Decisioni' e 'Azioni' con responsabile e scadenza solo se presenti. Non inventare fatti, nomi, responsabili o date; ometti una sezione senza evidenza. Sii conciso."
        case .automatic:
            return "Riassumi riunioni. Rispondi nella stessa lingua della trascrizione, con sezioni Markdown: riassunto (5-8 punti), decisioni e azioni con responsabile e scadenza solo se presenti. Non inventare fatti, nomi, responsabili o date; ometti una sezione senza evidenza. Sii conciso."
        case .spanish:
            return "Resume reuniones. Responde en español con secciones Markdown: 'Resumen' (5-8 puntos), 'Decisiones' y 'Acciones' con responsable y fecha solo si aparecen. No inventes hechos, nombres, responsables ni fechas; omite una sección sin evidencia. Sé conciso."
        case .french:
            return "Résume des réunions. Réponds en français avec des sections Markdown : 'Résumé' (5-8 points), 'Décisions' et 'Actions' avec responsable et échéance uniquement si indiqués. N'invente ni faits, ni noms, ni responsables, ni dates ; omets une section sans preuve. Sois concis."
        case .german:
            return "Fasse Besprechungen zusammen. Antworte auf Deutsch mit Markdown-Abschnitten: 'Zusammenfassung' (5-8 Punkte), 'Entscheidungen' und 'Aufgaben' mit Verantwortlichem und Frist nur wenn genannt. Erfinde keine Fakten, Namen, Verantwortlichen oder Daten; lasse einen Abschnitt ohne Beleg weg. Sei knapp."
        case .portuguese:
            return "Resume reuniões. Responde em português com secções Markdown: 'Resumo' (5-8 pontos), 'Decisões' e 'Ações' com responsável e prazo apenas quando indicados. Não inventes factos, nomes, responsáveis ou datas; omite uma secção sem evidência. Sê conciso."
        }
    }
}
