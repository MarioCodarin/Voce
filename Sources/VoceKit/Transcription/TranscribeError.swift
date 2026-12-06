import Foundation

/// Everything that can go wrong, with a message for every interface language.
public enum TranscribeError: LocalizedError, Equatable {
    case unsupportedFormat
    case unreadableAudio
    case exportFailed
    case emptyTranscript
    case unauthorized
    case missingKey
    case insufficientCredit
    case tooLarge
    case network
    case timeout
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, message: String)

    public var errorDescription: String? { message(for: .system) }

    public func message(for interface: InterfaceLanguage) -> String {
        let language = interface.resolved
        func pick(_ it: String, _ en: String, _ es: String, _ fr: String, _ de: String, _ pt: String) -> String {
            switch language {
            case .italian: it
            case .spanish: es
            case .french: fr
            case .german: de
            case .portuguese: pt
            default: en
            }
        }

        switch self {
        case .unsupportedFormat:
            return pick(
                "Formato non supportato. Usa m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus o webm.",
                "Unsupported format. Use m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus or webm.",
                "Formato no compatible. Usa m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus o webm.",
                "Format non pris en charge. Utilisez m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus ou webm.",
                "Nicht unterstütztes Format. Verwende m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus oder webm.",
                "Formato não suportado. Usa m4a, mp3, wav, flac, aac, mp4, mov, ogg, opus ou webm."
            )
        case .unreadableAudio:
            return pick(
                "Non riesco a leggere l’audio", "This audio file can’t be read",
                "No puedo leer el audio", "Impossible de lire l'audio",
                "Audio kann nicht gelesen werden", "Não consigo ler o áudio"
            )
        case .exportFailed:
            return pick(
                "Non riesco a preparare l’audio", "The audio couldn’t be prepared",
                "No puedo preparar el audio", "Impossible de préparer l'audio",
                "Audio konnte nicht vorbereitet werden", "Não consigo preparar o áudio"
            )
        case .emptyTranscript:
            return pick(
                "Trascrizione vuota", "Empty transcript", "Transcripción vacía",
                "Transcription vide", "Leeres Transkript", "Transcrição vazia"
            )
        case .unauthorized:
            return pick(
                "Chiave API non valida", "Invalid API key",
                "Clave de API no válida", "Clé API invalide",
                "Ungültiger API-Schlüssel", "Chave de API inválida"
            )
        case .missingKey:
            return pick(
                "Chiave API mancante: inseriscila in Impostazioni (⌘,)",
                "API key missing: add it in Settings (⌘,)",
                "Falta la clave de API: añádela en Ajustes (⌘,)",
                "Clé API manquante : ajoutez-la dans les réglages (⌘,)",
                "API-Schlüssel fehlt: Füge ihn in den Einstellungen hinzu (⌘,)",
                "Falta a chave de API: adiciona-a nos Ajustes (⌘,)"
            )
        case .insufficientCredit:
            return pick(
                "Credito API esaurito", "API credit exhausted",
                "Crédito de API agotado", "Crédit API épuisé",
                "API-Guthaben aufgebraucht", "Crédito de API esgotado"
            )
        case .tooLarge:
            return pick(
                "File troppo grande", "File too large", "Archivo demasiado grande",
                "Fichier trop volumineux", "Datei zu groß", "Arquivo demasiado grande"
            )
        case .network:
            return pick(
                "Rete assente", "No network connection", "Sin conexión de red",
                "Pas de connexion réseau", "Keine Netzwerkverbindung", "Sem ligação à rede"
            )
        case .timeout:
            return pick(
                "Il servizio non ha risposto in tempo", "The service timed out",
                "El servicio no respondió a tiempo", "Le service n'a pas répondu à temps",
                "Der Dienst hat nicht rechtzeitig geantwortet", "O serviço não respondeu a tempo"
            )
        case .rateLimited:
            return pick(
                "Il provider ha raggiunto il limite di richieste. Riprova tra poco.",
                "The provider hit a rate limit. Try again in a moment.",
                "El proveedor alcanzó su límite de solicitudes. Inténtalo de nuevo en un momento.",
                "Le fournisseur a atteint sa limite de requêtes. Réessayez dans un instant.",
                "Der Anbieter hat sein Anfrage-Limit erreicht. Versuche es gleich noch einmal.",
                "O fornecedor atingiu o limite de pedidos. Tenta novamente dentro de momentos."
            )
        case .server(_, let message):
            return message
        }
    }

    /// Worth trying again: connectivity loss, rate limiting, or a server-side fault.
    var isRetryable: Bool {
        switch self {
        case .network, .timeout, .rateLimited: true
        case .server(let status, _): status == 429 || status >= 500
        default: false
        }
    }

    /// Safe for logs: status codes only, never the provider message or user data.
    var logDescription: String {
        switch self {
        case .rateLimited(let after): "rateLimited(after=\(after.map { String(Int($0)) } ?? "none"))"
        case .server(let status, _): "server(\(status))"
        case .unsupportedFormat: "unsupportedFormat"
        case .unreadableAudio: "unreadableAudio"
        case .exportFailed: "exportFailed"
        case .emptyTranscript: "emptyTranscript"
        case .unauthorized: "unauthorized"
        case .missingKey: "missingKey"
        case .insufficientCredit: "insufficientCredit"
        case .tooLarge: "tooLarge"
        case .network: "network"
        case .timeout: "timeout"
        }
    }
}
