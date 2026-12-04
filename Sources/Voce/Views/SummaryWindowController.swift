import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import VoceKit

@MainActor
@Observable
private final class SummaryWindowState {
    var rawSummary = ""
    var isLoading = false
    var statusMessage = ""
    var statusIsError = false
    var copiedFlash = false
}

/// Optional AI summary/action items in their own window, visually separate from the
/// verbatim transcript. Generation starts when the window opens.
@MainActor
final class SummaryWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?
    var onSummary: ((String) -> Void)?

    private let fileName: String
    private let transcript: String
    private let language: TranscriptionLanguage
    private let state = SummaryWindowState()
    private var task: Task<Void, Never>?
    private var copyReset: Task<Void, Never>?
    private var hasGenerated = false

    init(fileName: String, transcript: String, language: TranscriptionLanguage, existingSummary: String? = nil) {
        self.fileName = fileName
        self.transcript = transcript
        self.language = language

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 580),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.summaryTitle
        window.minSize = NSSize(width: 500, height: 400)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let root = SummaryHostView(
            fileName: fileName,
            state: state,
            onCopy: { [weak self] in self?.copyClicked() },
            onRegenerate: { [weak self] in self?.regenerateClicked() },
            onSaveMarkdown: { [weak self] in self?.saveClicked() },
            onClose: { [weak self] in self?.window?.performClose(nil) }
        )
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        window.contentViewController = hosting

        if let existingSummary, !existingSummary.isEmpty {
            hasGenerated = true
            render(existingSummary)
        }
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    #if DEBUG
    convenience init(previewFileName: String, summary: String, language: TranscriptionLanguage) {
        self.init(fileName: previewFileName, transcript: "", language: language)
        hasGenerated = true
        render(summary)
    }
    #endif

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        if !hasGenerated { generate() }
    }

    private func generate() {
        guard !hasGenerated else { return }
        hasGenerated = true
        task?.cancel()
        state.rawSummary = ""
        state.isLoading = true
        state.statusMessage = Copy.summaryGenerating
        state.statusIsError = false

        let transcript = self.transcript
        let language = self.language
        let profile = VoceSettings.activeProvider
        task = Task { [weak self] in
            do {
                let summary = try await SummaryPass.summarize(
                    text: transcript,
                    language: language,
                    profile: profile
                )
                guard !Task.isCancelled else { return }
                self?.render(summary)
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.hasGenerated = false
                self.state.isLoading = false
                self.state.statusMessage = (error as? TranscribeError)?.message(for: Copy.lang)
                    ?? error.localizedDescription
                self.state.statusIsError = true
            }
        }
    }

    private func render(_ summary: String) {
        state.rawSummary = summary
        state.isLoading = false
        state.statusMessage = ""
        state.statusIsError = false
        onSummary?(summary)
    }

    private func copyClicked() {
        guard !state.rawSummary.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(state.rawSummary, forType: .string)
        copyReset?.cancel()
        state.copiedFlash = true
        copyReset = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.state.copiedFlash = false
        }
    }

    private func regenerateClicked() {
        hasGenerated = false
        generate()
    }

    private func saveClicked() {
        let content = state.rawSummary
        guard !content.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let base = (fileName as NSString).deletingPathExtension
        panel.nameFieldStringValue = base + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            state.statusMessage = Copy.saveFailedShort
            state.statusIsError = true
        }
    }

    func windowWillClose(_ notification: Notification) {
        task?.cancel()
        copyReset?.cancel()
        onClose?()
    }
}

private struct SummaryHostView: View {
    let fileName: String
    @Bindable var state: SummaryWindowState
    var onCopy: () -> Void
    var onRegenerate: () -> Void
    var onSaveMarkdown: () -> Void
    var onClose: () -> Void

    var body: some View {
        SummaryView(
            fileName: fileName,
            rawSummary: state.rawSummary,
            isLoading: state.isLoading,
            statusMessage: state.statusMessage,
            statusIsError: state.statusIsError,
            copiedFlash: state.copiedFlash,
            onCopy: onCopy,
            onRegenerate: onRegenerate,
            onSaveMarkdown: onSaveMarkdown,
            onClose: onClose
        )
    }
}
