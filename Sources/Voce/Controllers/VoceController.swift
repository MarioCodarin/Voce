import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VoceKit

/// Owns the main window's state: wires `DropHostView` + SwiftUI `MainContentView`,
/// sequential batch queue, history persistence, and sheet/window presentation.
@MainActor
final class VoceController: NSViewController {
    struct Session {
        let id: UUID
        var outcome: TranscriptionOutcome
        var sourceName: String
        var sourceURL: URL?
        var speakerNames: [Int: String]
        var recordID: UUID?
        var kept: Bool
        var meetingSummary: String?

        init(
            id: UUID = UUID(),
            outcome: TranscriptionOutcome,
            sourceName: String,
            sourceURL: URL?,
            speakerNames: [Int: String],
            recordID: UUID?,
            kept: Bool,
            meetingSummary: String? = nil
        ) {
            self.id = id
            self.outcome = outcome
            self.sourceName = sourceName
            self.sourceURL = sourceURL
            self.speakerNames = speakerNames
            self.recordID = recordID
            self.kept = kept
            self.meetingSummary = meetingSummary
        }
    }

    enum State {
        case idle
        case working
        case done(Session)
    }

    let appState = VoceAppState()
    private let job = TranscriptionJob()
    let archive = TranscriptArchive()
    var state = State.idle

    var onboarding: OnboardingWindowController?
    var summaryWindow: SummaryWindowController?
    var subtitleEditor: SubtitleEditorWindowController?
    private var pendingAfterOnboarding: [URL] = []
    private var copyFlashTask: Task<Void, Never>?

    // Sequential batch state. The queue survives between files, not between windows.
    var queueURLs: [URL] = []
    var queueItems: [QueueItem] = []
    var nextQueueIndex = 0
    var completedSessions: [Session] = []
    var queueFailures: [String] = []
    var failedURLs: [URL] = []
    var queueCancelled = false
    var lastFailure: Error?

    var currentSession: Session? {
        if case .done(let session) = state { return session }
        return nil
    }

    override func loadView() {
        let host = DropHostView(frame: NSRect(origin: .zero, size: Layout.defaultWindow))
        host.onTargetChange = { [weak self] targeted in self?.appState.isDropTargeted = targeted }
        // Hop out of the drag callback before any modal alert.
        host.onDrop = { [weak self] urls in DispatchQueue.main.async { self?.open(urls: urls) } }
        host.onRejected = { [weak self] urls in DispatchQueue.main.async { self?.handleRejected(urls) } }
        view = host
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let actions = VoceActions(
            chooseFile: { [weak self] in self?.chooseFile() },
            openSetup: { [weak self] in self?.presentOnboarding() },
            openSettings: { [weak self] in self?.showPreferences() },
            openRecent: { [weak self] summary in self?.openRecent(summary) },
            cancelWork: { [weak self] in self?.cancelWork() },
            copyTranscript: { [weak self] in self?.copyTranscript() },
            exportFormat: { [weak self] format in self?.export(format) },
            editSubtitles: { [weak self] in self?.showSubtitleEditor() },
            renameSpeakers: { [weak self] in self?.renameSpeakers() },
            showSummary: { [weak self] in self?.showSummary() },
            newTranscription: { [weak self] in self?.newTranscription() },
            selectQueueItem: { [weak self] index in self?.selectQueueSession(index) },
            textChanged: { [weak self] text in self?.transcriptTextChanged(text) },
            editFinished: { [weak self] text in self?.commitEditedText(text) }
        )

        let hosting = NSHostingView(rootView: MainContentView(state: appState, actions: actions))
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        NotificationCenter.default.addObserver(
            forName: VoceSettings.didChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Plain dispatch instead of a Task so AppKit refreshes stay outside Swift concurrency frames.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.settingsChanged() }
            }
        }

        render(.idle)
    }

    // MARK: - Public API (window, menu bar, onboarding)

    /// Whether closing the window or quitting would throw work away.
    var hasUnsavedWork: Bool {
        switch state {
        case .idle:
            return false
        case .working:
            return true
        case .done(let session):
            if !session.kept { return true }
            return completedSessions.contains { !$0.kept }
        }
    }

    /// Asks before discarding a running job or an unkept transcript. True means go ahead.
    func confirmDiscard(action: String) -> Bool {
        commitPendingEditIfNeeded()
        guard hasUnsavedWork else { return true }
        let alert = NSAlert()
        switch state {
        case .working:
            alert.messageText = Copy.discardWorkingTitle
            alert.informativeText = queueURLs.count > 1 ? Copy.discardQueueBody : Copy.discardWorkingBody
        default:
            alert.messageText = Copy.discardResultTitle
            alert.informativeText = Copy.discardResultBody
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: Copy.cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Starts transcribing one file, asking for credentials first when none are configured.
    func open(_ url: URL) {
        open(urls: [url])
    }

    /// Enqueues several files and processes them one after another.
    func open(urls: [URL]) {
        commitPendingEditIfNeeded()
        let supported = urls.filter { url in
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            return !isDirectory && AudioFormat.isSupported(extension: url.pathExtension)
        }
        guard !supported.isEmpty else {
            showIdleBanner(TranscribeError.unsupportedFormat.message(for: Copy.lang), style: .error)
            return
        }
        guard Secrets.hasCredentials(for: VoceSettings.activeProvider) else {
            presentOnboarding(pending: supported)
            return
        }
        guard confirmDiscard(action: Copy.continueAction) else { return }
        startQueue(supported)
    }

    func showPreferences() {
        NSApp.sendAction(#selector(AppDelegate.showPreferences), to: nil, from: nil)
    }

    func focusWindow() {
        view.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func openRecentByID(_ id: UUID) {
        guard let summary = archive.list().first(where: { $0.id == id }) else { return }
        openRecent(summary)
        focusWindow()
    }

    // MARK: - Job lifecycle

    func startQueue(_ urls: [URL]) {
        job.cancel()
        queueURLs = urls
        queueItems = urls.map { QueueItem(name: $0.lastPathComponent, state: .pending) }
        completedSessions = []
        queueFailures = []
        failedURLs = []
        queueCancelled = false
        lastFailure = nil
        nextQueueIndex = 0
        startNext()
    }

    private func startNext() {
        guard nextQueueIndex < queueURLs.count else {
            finishQueue()
            return
        }
        let index = nextQueueIndex
        let url = queueURLs[index]
        queueItems[index].state = .active

        let profile = VoceSettings.activeProvider
        let language = VoceSettings.language
        let label = language.speakerLabel(for: Copy.lang)
        let cleanup = VoceSettings.cleanupEnabled

        appState.workingFileName = url.lastPathComponent
        appState.workingModelName = profile.sttDisplayName
        appState.workingStatusText = TranscriptionStatus.listening.displayText(for: Copy.lang)
        appState.workingIsIndeterminate = false
        appState.workingProgress = 0
        appState.workingStartedAt = Date()
        appState.queueItems = queueItems
        render(.working)

        job.start(
            url,
            profile: profile,
            language: language,
            speakerLabel: label,
            cleanupEnabled: cleanup
        ) { [weak self] event in
            guard let self else { return }
            switch event {
            case .progress(let value, let status):
                self.appState.workingStatusText = status.displayText(for: Copy.lang)
                self.appState.workingIsIndeterminate = status.isIndeterminate
                if !status.isIndeterminate {
                    self.appState.workingProgress = max(self.appState.workingProgress, value)
                }
            case .finished(let outcome):
                self.finish(outcome, file: url, index: index)
            case .failed(let error):
                self.fail(error, file: url, index: index)
            }
        }
    }

    private func finish(_ outcome: TranscriptionOutcome, file: URL, index: Int) {
        queueItems[index].state = .done
        var recordID: UUID?
        if VoceSettings.historyEnabled {
            let record = TranscriptRecord(outcome: outcome, sourceName: file.lastPathComponent)
            if archive.save(record) { recordID = record.id }
        }
        let session = Session(
            outcome: outcome,
            sourceName: file.lastPathComponent,
            sourceURL: file,
            speakerNames: [:],
            recordID: recordID,
            kept: recordID != nil
        )
        completedSessions.append(session)
        nextQueueIndex = index + 1
        appState.queueItems = queueItems
        postHistoryChanged()
        refreshIdle()

        if nextQueueIndex < queueURLs.count {
            startNext()
        } else {
            finishQueue()
        }
    }

    private func finishQueue() {
        notifyIfBackground()
        if !completedSessions.isEmpty {
            render(.done(completedSessions[completedSessions.count - 1]))
            if completedSessions.count > 1 {
                Announcer.say(Copy.queueCompleted(completedSessions.count))
            } else {
                Announcer.say(Copy.completed)
            }
            return
        }

        render(.idle)
        let retry = failedURLs
        let message: String
        if queueCancelled {
            message = Copy.cancelled
        } else if queueFailures.count == 1 {
            message = queueFailures[0]
        } else if queueFailures.isEmpty {
            message = Copy.cancelled
        } else {
            message = Copy.queueFailedAll(queueFailures.count)
        }
        let actionTitle: String?
        let action: (() -> Void)?
        switch lastFailure as? TranscribeError {
        case .missingKey?:
            actionTitle = Copy.setupButton
            action = { [weak self] in self?.presentOnboarding(pending: retry) }
        case .unauthorized?, .insufficientCredit?:
            actionTitle = Copy.openSettings
            action = { [weak self] in self?.showPreferences() }
        default:
            actionTitle = retry.isEmpty ? nil : Copy.retry
            action = { [weak self] in self?.startQueue(retry) }
        }
        showIdleBanner(message, style: .error, actionTitle: actionTitle, action: action)
    }

    @objc func cancelWork() {
        guard case .working = state else { return }
        job.cancel()
        queueCancelled = true
        nextQueueIndex = queueURLs.count
        if completedSessions.isEmpty {
            render(.idle)
            showIdleBanner(Copy.cancelled, style: .info)
        } else {
            render(.done(completedSessions[completedSessions.count - 1]))
        }
    }

    func resetQueue() {
        job.cancel()
        queueURLs = []
        queueItems = []
        completedSessions = []
        queueFailures = []
        failedURLs = []
        queueCancelled = false
        lastFailure = nil
        nextQueueIndex = 0
    }

    @objc func newTranscription() {
        commitPendingEditIfNeeded()
        guard confirmDiscard(action: Copy.newTranscript) else { return }
        resetQueue()
        render(.idle)
        refreshIdle()
    }

    @objc func showHistory() {
        commitPendingEditIfNeeded()
        guard confirmDiscard(action: Copy.menuShowHistory) else { return }
        resetQueue()
        render(.idle)
        refreshIdle()
    }

    // MARK: - Onboarding

    func presentOnboarding(pending: [URL]? = nil) {
        if let onboarding {
            if let pending { pendingAfterOnboarding = pending }
            onboarding.window?.makeKeyAndOrderFront(nil)
            return
        }
        if let pending { pendingAfterOnboarding = pending }
        let first = pendingAfterOnboarding.first?.lastPathComponent
        let extra = pendingAfterOnboarding.count > 1 ? pendingAfterOnboarding.count - 1 : 0
        let pendingLabel = first.map { extra > 0 ? "\($0)  +\(extra)" : $0 }
        let controller = OnboardingWindowController(pendingFileName: pendingLabel)
        controller.onFinish = { [weak self] in
            guard let self else { return }
            let files = self.pendingAfterOnboarding
            self.pendingAfterOnboarding = []
            self.dismissOnboarding()
            self.refreshIdle()
            if !files.isEmpty { self.open(urls: files) }
        }
        controller.onSkip = { [weak self] in
            guard let self else { return }
            self.pendingAfterOnboarding = []
            self.dismissOnboarding()
            self.refreshIdle()
        }
        onboarding = controller
        if let window = view.window, let sheet = controller.window {
            window.beginSheet(sheet)
        } else {
            controller.showWindow(nil)
        }
    }

    private func dismissOnboarding() {
        if let window = view.window, let sheet = onboarding?.window {
            window.endSheet(sheet)
        }
        onboarding?.window?.orderOut(nil)
        onboarding = nil
    }

    // MARK: - Errors & Helpers

    private func fail(_ error: Error, file: URL, index: Int) {
        queueItems[index].state = .failed
        let name = file.lastPathComponent
        let detail = (error as? TranscribeError)?.message(for: Copy.lang) ?? error.localizedDescription
        let message: String
        if error as? TranscribeError == .network {
            message = Copy.offline(name)
        } else {
            message = "\(name): \(detail)"
        }
        queueFailures.append(message)
        failedURLs.append(file)
        lastFailure = error
        nextQueueIndex = index + 1
        appState.queueItems = queueItems

        if isFatal(error) {
            failedURLs = Array(queueURLs[index...])
            nextQueueIndex = queueURLs.count
            finishQueue()
        } else if nextQueueIndex < queueURLs.count {
            startNext()
        } else {
            finishQueue()
        }
    }

    private func isFatal(_ error: Error) -> Bool {
        guard let error = error as? TranscribeError else { return false }
        switch error {
        case .missingKey, .unauthorized, .insufficientCredit, .network, .rateLimited:
            return true
        default:
            return false
        }
    }

    private func handleRejected(_: [URL]) {
        guard case .idle = state else { return }
        showIdleBanner(TranscribeError.unsupportedFormat.message(for: Copy.lang), style: .error)
    }

    private func notifyIfBackground() {
        guard !NSApp.isActive else { return }
        NSApp.requestUserAttention(.informationalRequest)
    }

    // MARK: - Rendering

    func render(_ newState: State) {
        state = newState
        switch newState {
        case .idle:
            appState.screen = .idle
            appState.idleBanner = nil
            appState.isEditing = false
            refreshIdle()
        case .working:
            appState.screen = .working
            appState.isEditing = false
        case .done(let session):
            let text = SpeakerRenamer.apply(
                session.outcome.transcript.text,
                names: session.speakerNames,
                label: session.outcome.speakerLabel
            )
            let selected = completedSessions.firstIndex { $0.id == session.id } ?? 0
            appState.isEditing = false
            appState.copiedFlash = false
            appState.resultFileName = session.sourceName
            appState.resultCaption = caption(for: session.outcome)
            appState.resultText = text
            appState.speakerLabel = session.outcome.speakerLabel
            appState.speakerNames = session.speakerNames
            appState.speakerCount = session.outcome.transcript.speakerIndices.count
            appState.queueNames = completedSessions.map(\.sourceName)
            appState.selectedQueueIndex = selected
            appState.resultDocumentRevision += 1
            let (banner, isError) = queueBanner()
            let failureAction = queueFailureAction()
            if let banner {
                appState.resultBanner = VoceAppState.BannerState(
                    message: banner,
                    style: isError ? .error : .info,
                    actionTitle: failureAction?.title,
                    action: failureAction?.action
                )
            } else {
                appState.resultBanner = nil
            }
            appState.screen = .done
        }
    }

    func showIdleBanner(
        _ message: String?,
        style: VoceAppState.BannerStyle = .error,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        guard let message else {
            appState.idleBanner = nil
            return
        }
        appState.idleBanner = VoceAppState.BannerState(
            message: message,
            style: style,
            actionTitle: actionTitle,
            action: action
        )
        Announcer.say(message)
    }

    func replaceSession(_ session: Session) {
        if let index = completedSessions.firstIndex(where: { $0.id == session.id }) {
            completedSessions[index] = session
        }
        state = .done(session)
    }

    func commitPendingEditIfNeeded() {
        guard appState.isEditing else { return }
        appState.isEditing = false
        appState.requestCommitEditToken += 1
    }

    func flashCopied() {
        copyFlashTask?.cancel()
        appState.copiedFlash = true
        Announcer.say(Copy.copiedAnnouncement)
        copyFlashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.appState.copiedFlash = false
        }
    }

    private func selectQueueSession(_ index: Int) {
        guard completedSessions.indices.contains(index) else { return }
        commitPendingEditIfNeeded()
        render(.done(completedSessions[index]))
    }

    private func transcriptTextChanged(_ text: String) {
        guard var session = currentSession else { return }
        session.outcome.transcript.text = text
        session.kept = false
        appState.resultText = text
        replaceSession(session)
    }

    private func commitEditedText(_ text: String) {
        appState.isEditing = false
        guard var session = currentSession else { return }
        session.outcome.transcript.text = text
        appState.resultText = text
        if let id = session.recordID {
            archive.updateText(id: id, text: text)
            session.kept = true
        }
        replaceSession(session)
        appState.resultCaption = caption(for: session.outcome)
        postHistoryChanged()
    }

    private func openRecent(_ summary: TranscriptSummary) {
        commitPendingEditIfNeeded()
        guard confirmDiscard(action: Copy.continueAction) else { return }
        resetQueue()
        do {
            guard let record = try archive.load(id: summary.id) else { return }
            let session = Session(
                outcome: record.outcome,
                sourceName: record.sourceName,
                sourceURL: nil,
                speakerNames: record.namesBySpeaker,
                recordID: record.id,
                kept: true,
                meetingSummary: record.meetingSummary
            )
            render(.done(session))
        } catch {
            Log.error(.storage, error, context: "recent load failed")
            showIdleBanner(Copy.importFailed, style: .error)
        }
    }

    func saveMeetingSummary(_ summary: String) {
        guard var session = currentSession else { return }
        session.meetingSummary = summary
        if let id = session.recordID {
            archive.updateMeetingSummary(id: id, summary: summary)
            session.kept = true
        }
        replaceSession(session)
        postHistoryChanged()
    }

    private func queueFailureAction() -> (title: String, action: () -> Void)? {
        guard !failedURLs.isEmpty, !queueFailures.isEmpty else { return nil }
        let retry = failedURLs
        switch lastFailure as? TranscribeError {
        case .missingKey?:
            return (Copy.setupButton, { [weak self] in self?.presentOnboarding(pending: retry) })
        case .unauthorized?, .insufficientCredit?:
            return (Copy.openSettings, { [weak self] in self?.showPreferences() })
        default:
            return (Copy.retryFailed, { [weak self] in self?.retryFailedFiles() })
        }
    }

    private func retryFailedFiles() {
        let urls = failedURLs
        guard !urls.isEmpty else { return }
        guard confirmDiscard(action: Copy.continueAction) else { return }
        startQueue(urls)
    }

    private func queueBanner() -> (String?, Bool) {
        guard !completedSessions.isEmpty else { return (nil, false) }
        if queueFailures.count == 1 {
            return (queueFailures[0], true)
        }
        if !queueFailures.isEmpty {
            return (Copy.queuePartial(completedSessions.count, queueFailures.count), true)
        }
        if queueCancelled {
            return (Copy.queueCancelled(completedSessions.count), false)
        }
        if completedSessions.count > 1 {
            return (Copy.queueCompleted(completedSessions.count), false)
        }
        return (nil, false)
    }

    func caption(for outcome: TranscriptionOutcome) -> String {
        Copy.caption(
            words: outcome.wordCount,
            modelName: outcome.modelDisplayName,
            duration: outcome.durationSeconds,
            speakers: outcome.transcript.speakerIndices.count
        )
    }

    // MARK: - Idle state

    func refreshIdle() {
        let profile = VoceSettings.activeProvider
        appState.hasCredentials = Secrets.hasCredentials(for: profile)
        appState.providerName = profile.providerName
        appState.modelName = profile.sttDisplayName
        appState.languageName = VoceSettings.language.displayName(for: Copy.lang)
        appState.historyEnabled = VoceSettings.historyEnabled
        appState.recent = VoceSettings.historyEnabled ? archive.list() : []
    }

    private func settingsChanged() {
        refreshIdle()
        raiseHistoryChanged()
    }

    func postHistoryChanged() {
        raiseHistoryChanged()
    }

    private func raiseHistoryChanged() {
        NotificationCenter.default.post(name: .voceHistoryChanged, object: nil)
    }
}

extension Notification.Name {
    static let voceHistoryChanged = Notification.Name("com.mariocodarin.voce.historyChanged")
}
