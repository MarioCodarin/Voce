import AppKit
import UniformTypeIdentifiers
import VoceKit

// MARK: - File selection, exports, auxiliary windows, and menu validation

extension VoceController: NSMenuItemValidation {
    @objc func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let extra = AudioFormat.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = [.audio] + extra
        panel.message = Copy.chooseFileMessage
        guard panel.runModal() == .OK else { return }
        open(urls: panel.urls)
    }

    @objc func copyTranscript() {
        commitPendingEditIfNeeded()
        guard var session = currentSession else { return }
        let text = SpeakerRenamer.apply(
            session.outcome.transcript.text,
            names: session.speakerNames,
            label: session.outcome.speakerLabel
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        session.kept = true
        replaceSession(session)
        flashCopied()
    }

    @objc func saveTranscript() {
        export(VoceSettings.lastExportFormat)
    }

    @objc func exportSRT() {
        export(.srt)
    }

    @objc func exportVTT() {
        export(.vtt)
    }

    func export(_ format: OutputFormat) {
        commitPendingEditIfNeeded()
        guard var session = currentSession else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .plainText]
        let base = (session.sourceName as NSString).deletingPathExtension
        panel.nameFieldStringValue = base + "." + format.fileExtension
        if let sourceURL = session.sourceURL {
            panel.directoryURL = sourceURL.deletingLastPathComponent()
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let content = format.render(outcome: session.outcome, speakerNames: session.speakerNames)
        do {
            try content.write(to: destination, atomically: true, encoding: .utf8)
            session.kept = true
            replaceSession(session)
            VoceSettings.lastExportFormat = format
            NSWorkspace.shared.activateFileViewerSelecting([destination])
            Log.info(.app, "exported \(format.rawValue) words=\(session.outcome.wordCount)")
        } catch {
            Log.error(.app, error, context: "export failed")
            presentSaveError(error)
        }
    }

    @objc func showSubtitleEditor() {
        commitPendingEditIfNeeded()
        guard let session = currentSession else { return }
        let cues = SubtitleFormatter.cues(
            from: session.outcome.transcript.segments,
            duration: session.outcome.durationSeconds,
            speakerNames: session.speakerNames,
            label: session.outcome.speakerLabel
        )
        guard !cues.isEmpty else { return }
        subtitleEditor?.close()
        let editor = SubtitleEditorWindowController(
            fileName: session.sourceName,
            cues: cues,
            duration: session.outcome.durationSeconds,
            audioURL: session.sourceURL
        )
        editor.onClose = { [weak self] in self?.subtitleEditor = nil }
        subtitleEditor = editor
        editor.showWindow(nil)
    }

    @objc func showSummary() {
        commitPendingEditIfNeeded()
        guard let session = currentSession,
              !session.outcome.transcript.text.isEmpty else { return }
        summaryWindow?.close()
        let window = SummaryWindowController(
            fileName: session.sourceName,
            transcript: session.outcome.transcript.text,
            language: session.outcome.language,
            existingSummary: session.meetingSummary
        )
        window.onSummary = { [weak self] summary in self?.saveMeetingSummary(summary) }
        window.onClose = { [weak self] in self?.summaryWindow = nil }
        summaryWindow = window
        window.showWindow(nil)
    }

    @objc func renameSpeakers() {
        commitPendingEditIfNeeded()
        guard let session = currentSession else { return }
        let indices = session.outcome.transcript.speakerIndices
        guard !indices.isEmpty else {
            showIdleBanner(Copy.noSpeakers, style: .info)
            return
        }
        let sheet = SpeakerRenameSheet(
            indices: indices,
            names: session.speakerNames,
            label: session.outcome.speakerLabel
        ) { [weak self] names, addToGlossary in
            guard let self, var updated = self.currentSession else { return }
            updated.speakerNames = names
            if let id = updated.recordID {
                self.archive.updateSpeakerNames(id: id, names: names)
                updated.kept = true
            }
            if addToGlossary, !names.isEmpty {
                let saved = Glossary.add(terms: Array(names.values))
                Announcer.say(saved ? Copy.glossaryNamesAdded : Copy.glossaryNamesNotAdded)
            }
            self.replaceSession(updated)
            self.render(.done(updated))
            self.postHistoryChanged()
        }
        if let window = view.window {
            sheet.present(asSheetFor: window)
        }
    }

    private func presentSaveError(_ error: Error) {
        if let window = view.window {
            NSAlert(error: error).beginSheetModal(for: window)
        } else {
            NSAlert(error: error).runModal()
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(cancelWork):
            if case .working = state { return true }
            return false
        case #selector(copyTranscript), #selector(saveTranscript),
             #selector(exportSRT), #selector(exportVTT), #selector(showSummary), #selector(showSubtitleEditor):
            if case .done = state { return true }
            return false
        case #selector(renameSpeakers):
            if case .done(let session) = state {
                return !session.outcome.transcript.speakerIndices.isEmpty
            }
            return false
        default:
            return true
        }
    }
}
