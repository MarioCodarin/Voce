#if DEBUG
import Foundation
import VoceKit

extension VoceController {
    /// Screenshot aid (debug builds only): `VOCE_PREVIEW=idle|setup|error|working|waiting|result`.
    func debugPreview(_ name: String) {
        switch name {
        case "idle":
            render(.idle)
        case "idle-recent":
            render(.idle)
            appState.hasCredentials = true
            appState.providerName = "OpenRouter"
            appState.modelName = TranscriptionModel.maiTranscribe25.displayName
            appState.historyEnabled = true
            appState.recent = [
                TranscriptSummary(
                    createdAt: Date().addingTimeInterval(-3600),
                    sourceName: "Riunione del board.m4a",
                    modelID: TranscriptionModel.maiTranscribe25.rawValue,
                    language: "it",
                    durationSeconds: 5_420,
                    wordCount: 8_140,
                    speakerCount: 4
                ),
                TranscriptSummary(
                    createdAt: Date().addingTimeInterval(-86_400),
                    sourceName: "Intervista di esempio.m4a",
                    modelID: TranscriptionModel.maiTranscribe25.rawValue,
                    language: "it",
                    durationSeconds: 1_860,
                    wordCount: 2_310,
                    speakerCount: 2
                ),
                TranscriptSummary(
                    createdAt: Date().addingTimeInterval(-3 * 86_400),
                    sourceName: "Nota vocale.m4a",
                    modelID: TranscriptionModel.scribeV2.rawValue,
                    language: "it",
                    durationSeconds: 94,
                    wordCount: 210,
                    speakerCount: 1
                )
            ]
        case "idle-history-empty":
            render(.idle)
            appState.hasCredentials = true
            appState.providerName = "OpenRouter"
            appState.modelName = TranscriptionModel.maiTranscribe25.displayName
            appState.historyEnabled = true
            appState.recent = []
        case "setup":
            render(.idle)
            appState.hasCredentials = false
            appState.providerName = "OpenRouter"
            appState.modelName = TranscriptionModel.maiTranscribe25.displayName
            appState.historyEnabled = true
            appState.recent = []
        case "error":
            render(.idle)
            showIdleBanner(
                "registrazione.m4a: Non riesco a raggiungere il servizio. Controlla la connessione e riprova.",
                style: .error,
                actionTitle: Copy.retry
            ) {}
        case "working", "waiting":
            appState.workingFileName = "Intervista di esempio.m4a"
            appState.workingModelName = TranscriptionModel.maiTranscribe25.displayName
            appState.workingStartedAt = Date()
            appState.queueItems = []
            render(.working)
            if name == "working" {
                let status = TranscriptionStatus.chunk(index: 2, total: 5)
                appState.workingStatusText = status.displayText(for: Copy.lang)
                appState.workingIsIndeterminate = status.isIndeterminate
                appState.workingProgress = 0.42
            } else {
                let status = TranscriptionStatus.uploading(index: 3, total: 5)
                appState.workingStatusText = status.displayText(for: Copy.lang)
                appState.workingIsIndeterminate = status.isIndeterminate
                appState.workingProgress = 0.55
            }
        case "working-queue":
            let queue = [
                QueueItem(name: "Intervista di esempio.m4a", state: .done),
                QueueItem(name: "Riunione del board.m4a", state: .active),
                QueueItem(name: "Nota vocale.m4a", state: .pending),
                QueueItem(name: "Lezione di prova.m4a", state: .pending)
            ]
            appState.workingFileName = "Riunione del board.m4a"
            appState.workingModelName = TranscriptionModel.maiTranscribe25.displayName
            appState.workingStartedAt = Date()
            appState.queueItems = queue
            render(.working)
            let status = TranscriptionStatus.chunk(index: 2, total: 3)
            appState.workingStatusText = status.displayText(for: Copy.lang)
            appState.workingIsIndeterminate = status.isIndeterminate
            appState.workingProgress = 0.36
        case "result":
            resetQueue()
            let paragraph = "Buongiorno a tutti e grazie di essere qui. Oggi parleremo di come costruire una piccola app per il Mac che trascrive l'audio in italiano, partendo da un file registrato con il telefono. La parte più difficile non è il riconoscimento, ma tutto quello che c'è intorno: file lunghi, rete instabile, errori comprensibili. "
            let outcome = TranscriptionOutcome(
                transcript: RichTranscript(segments: [
                    TranscriptSegment(speaker: 1, text: String(repeating: paragraph, count: 4), start: 0),
                    TranscriptSegment(speaker: 2, text: "Esatto, e poi c'è il tema dei nomi: senza un glossario il modello li sbaglia quasi sempre.", start: 3720)
                ]),
                model: .maiTranscribe25,
                durationSeconds: 3720
            )
            let session = Session(
                outcome: outcome,
                sourceName: "Intervista di esempio.m4a",
                sourceURL: nil,
                speakerNames: [1: "Anna", 2: "Marco"],
                recordID: nil,
                kept: false
            )
            render(.done(session))
        case "subtitle-editor":
            resetQueue()
            let outcome = TranscriptionOutcome(
                transcript: RichTranscript(segments: [
                    TranscriptSegment(speaker: 1, text: "Buongiorno a tutti, iniziamo la riunione.", start: 0),
                    TranscriptSegment(speaker: 2, text: "Primo punto: il budget per il viaggio.", start: 5),
                    TranscriptSegment(speaker: 1, text: "Va bene, lo approviamo.", start: 9)
                ]),
                model: .maiTranscribe25,
                durationSeconds: 14
            )
            let session = Session(
                outcome: outcome,
                sourceName: "Riunione di esempio.m4a",
                sourceURL: nil,
                speakerNames: [1: "Anna", 2: "Marco"],
                recordID: nil,
                kept: false
            )
            render(.done(session))
            showSubtitleEditor()
        case "result-edit":
            resetQueue()
            let outcome = TranscriptionOutcome(
                transcript: RichTranscript(segments: [
                    TranscriptSegment(speaker: 1, text: "Ciao a tutti, questa è una prova di modifica del testo trascritto. Puoi correggere un nome o una frase senza toccare i sottotitoli.", start: 0),
                    TranscriptSegment(speaker: 2, text: "Perfetto, così il testo copiato e salvato è sempre quello giusto.", start: 20)
                ]),
                model: .maiTranscribe25,
                durationSeconds: 90
            )
            let session = Session(
                outcome: outcome,
                sourceName: "Intervista di esempio.m4a",
                sourceURL: nil,
                speakerNames: [1: "Anna", 2: "Marco"],
                recordID: nil,
                kept: false
            )
            render(.done(session))
            appState.isEditing = true
        case "result-queue":
            resetQueue()
            let paragraph = "Buongiorno a tutti e grazie di essere qui. Oggi parleremo del progetto, delle scadenze e delle prossime attività. "
            let names = ["Intervista di esempio.m4a", "Riunione del board.m4a", "Nota vocale.m4a"]
            for (index, name) in names.enumerated() {
                let outcome = TranscriptionOutcome(
                    transcript: RichTranscript(segments: [
                        TranscriptSegment(speaker: 1, text: String(repeating: paragraph, count: 2), start: 0),
                        TranscriptSegment(speaker: 2, text: "Chiudo io con una nota: la prossima riunione è giovedì.", start: 120)
                    ]),
                    model: .maiTranscribe25,
                    durationSeconds: 600
                )
                completedSessions.append(Session(
                    outcome: outcome,
                    sourceName: name,
                    sourceURL: nil,
                    speakerNames: [1: "Anna", 2: "Marco"],
                    recordID: nil,
                    kept: index == 0
                ))
            }
            queueURLs = names.map { URL(fileURLWithPath: "/tmp/\($0)") }
            queueItems = names.map { QueueItem(name: $0, state: .done) }
            nextQueueIndex = names.count
            if let last = completedSessions.last { render(.done(last)) }
        default:
            break
        }
    }
}
#endif
