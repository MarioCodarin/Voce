import Foundation
import Observation
import VoceKit

/// Reactive UI state shared between `VoceController` and the SwiftUI screen hierarchy.
@MainActor
@Observable
final class VoceAppState {
    enum Screen: Equatable {
        case idle
        case working
        case done
    }

    enum BannerStyle: Equatable {
        case error
        case info
        case success
    }

    struct BannerState: Identifiable {
        let id = UUID()
        let message: String
        let style: BannerStyle
        let actionTitle: String?
        let action: (() -> Void)?
    }

    var screen: Screen = .idle

    // Idle
    var hasCredentials = true
    var providerName = "OpenRouter"
    var modelName = "MAI-Transcribe 2.5"
    var languageName = "Italiano"
    var recent: [TranscriptSummary] = []
    var historyEnabled = false
    var isDropTargeted = false
    var idleBanner: BannerState?

    // Working
    var workingFileName = ""
    var workingModelName = ""
    var workingStatusText = ""
    var workingIsIndeterminate = false
    var workingProgress: Double = 0
    var workingStartedAt = Date()
    var queueItems: [QueueItem] = []

    // Result
    var resultFileName = ""
    var resultCaption = ""
    var resultText = ""
    var speakerLabel = "Parlante"
    var speakerNames: [Int: String] = [:]
    var speakerCount = 0
    var queueNames: [String] = []
    var selectedQueueIndex = 0
    var isEditing = false
    var copiedFlash = false
    var resultBanner: BannerState?
    var resultDocumentRevision = 0
    var requestCommitEditToken = 0
    var requestFocusFindToken = 0
}

/// User actions routed from SwiftUI views back to `VoceController`.
@MainActor
struct VoceActions {
    var chooseFile: () -> Void
    var openSetup: () -> Void
    var openSettings: () -> Void
    var openRecent: (TranscriptSummary) -> Void
    var cancelWork: () -> Void
    var copyTranscript: () -> Void
    var exportFormat: (OutputFormat) -> Void
    var editSubtitles: () -> Void
    var renameSpeakers: () -> Void
    var showSummary: () -> Void
    var newTranscription: () -> Void
    var selectQueueItem: (Int) -> Void
    var textChanged: (String) -> Void
    var editFinished: (String) -> Void
}
