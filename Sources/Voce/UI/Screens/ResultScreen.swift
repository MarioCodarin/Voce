import AppKit
import SwiftUI
import VoceKit

/// Final screen: file header, metadata, inline actions, and scrollable reading-width transcript.
struct ResultScreen: View {
    @Bindable var state: VoceAppState
    let actions: VoceActions

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            header

            if let banner = state.resultBanner {
                BannerView(banner: banner)
            }

            Divider()
                .overlay(VoceTheme.hairline.opacity(0.5))

            TranscriptTextView(
                text: state.resultText,
                speakerLabel: state.speakerLabel,
                speakerNames: state.speakerNames,
                isEditing: state.isEditing,
                documentRevision: state.resultDocumentRevision,
                commitToken: state.requestCommitEditToken,
                onTextChanged: actions.textChanged,
                onEditFinished: actions.editFinished
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, Layout.side)
        .padding(.top, Layout.top - Space.s)
        .padding(.bottom, Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Space.l) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.resultFileName)
                    .font(VoceTheme.FontStyle.title)
                    .foregroundStyle(VoceTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(state.resultCaption)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)
                    .lineLimit(1)

                HStack(spacing: Space.l) {
                    if state.speakerCount >= 1 {
                        Button(Copy.renameSpeakers, action: actions.renameSpeakers)
                            .buttonStyle(VoceLinkButtonStyle())
                            .help(Copy.speakerSheetBody)
                    }

                    Button(state.isEditing ? Copy.finishEditing : Copy.editTranscript) {
                        if state.isEditing {
                            state.requestCommitEditToken += 1
                        } else {
                            state.isEditing = true
                        }
                    }
                    .buttonStyle(VoceLinkButtonStyle())
                    .help(Copy.editHelp)

                    Button(Copy.summary, action: actions.showSummary)
                        .buttonStyle(VoceLinkButtonStyle())
                        .help(Copy.summaryDisclaimer)
                }
                .padding(.top, 2)

                if state.queueNames.count > 1 {
                    Picker("", selection: Binding(
                        get: { state.selectedQueueIndex },
                        set: { actions.selectQueueItem($0) }
                    )) {
                        ForEach(Array(state.queueNames.enumerated()), id: \.offset) { idx, name in
                            Text(name).tag(idx)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 160, maxWidth: 260)
                    .padding(.top, 2)
                }

                if state.isEditing {
                    Text(Copy.editHelp)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: Space.m)

            HStack(spacing: Space.s) {
                Button(action: actions.newTranscription) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(VoceTheme.muted)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Copy.newTranscript + " (⌘N)")
                .accessibilityLabel(Copy.newTranscript)

                Menu {
                    Button(Copy.menuEditSubtitles, action: actions.editSubtitles)
                    Divider()
                    ForEach(OutputFormat.allCases, id: \.self) { format in
                        Button(Copy.exportTitle(format)) {
                            actions.exportFormat(format)
                        }
                    }
                } label: {
                    Text(Copy.export)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .padding(.horizontal, Space.m)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                        .fill(VoceTheme.control)
                )

                Button(state.copiedFlash ? Copy.copied : Copy.copy, action: actions.copyTranscript)
                    .buttonStyle(VoceButtonStyle(accent: true))
                    .help(Copy.copy + " (⇧⌘C)")
            }
        }
    }
}

/// Native `NSTextView` wrapper preserving `⌘F` Find Bar, speaker color styling,
/// 660 pt reading measure, and smooth inline editing.
struct TranscriptTextView: NSViewRepresentable {
    let text: String
    let speakerLabel: String
    let speakerNames: [Int: String]
    let isEditing: Bool
    let documentRevision: Int
    let commitToken: Int
    let onTextChanged: (String) -> Void
    let onEditFinished: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let textView = ReadingTextView()
        textView.applyTranscriptStyle()
        textView.setAccessibilityLabel(Copy.transcript)
        textView.delegate = context.coordinator
        scroll.documentView = textView

        context.coordinator.textView = textView
        context.coordinator.applyDocument(text: text, label: speakerLabel, names: speakerNames)
        context.coordinator.lastRevision = documentRevision
        context.coordinator.lastCommitToken = commitToken
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        if context.coordinator.lastRevision != documentRevision {
            context.coordinator.lastRevision = documentRevision
            context.coordinator.applyDocument(text: text, label: speakerLabel, names: speakerNames)
            textView.scrollToBeginningOfDocument(nil)
        }

        if textView.isEditable != isEditing {
            textView.isEditable = isEditing
            textView.isSelectable = true
            if isEditing {
                textView.window?.makeFirstResponder(textView)
            }
        }

        if context.coordinator.lastCommitToken != commitToken {
            context.coordinator.lastCommitToken = commitToken
            textView.isEditable = false
            context.coordinator.restylePreservingSelection()
            onEditFinished(textView.string)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TranscriptTextView
        weak var textView: ReadingTextView?
        var lastRevision = -1
        var lastCommitToken = 0

        init(parent: TranscriptTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard parent.isEditing, let textView else { return }
            parent.onTextChanged(textView.string)
        }

        func applyDocument(text: String, label: String, names: [Int: String]) {
            textView?.textStorage?.setAttributedString(Self.styled(text, label: label, names: names))
        }

        func restylePreservingSelection() {
            guard let textView else { return }
            let selected = textView.selectedRange()
            textView.textStorage?.setAttributedString(
                Self.styled(textView.string, label: parent.speakerLabel, names: parent.speakerNames)
            )
            let length = textView.string.count
            textView.setSelectedRange(NSRange(location: min(selected.location, length), length: 0))
        }

        static func styled(_ text: String, label: String, names: [Int: String]) -> NSAttributedString {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 5
            let body: [NSAttributedString.Key: Any] = [
                .font: Typo.body,
                .foregroundColor: Palette.ink,
                .paragraphStyle: paragraph
            ]
            let speaker: [NSAttributedString.Key: Any] = [
                .font: Typo.labelStrong,
                .foregroundColor: Palette.accentText
            ]
            let knownNames = Set(names.values.map { $0.trimmingCharacters(in: .whitespaces) })

            let result = NSMutableAttributedString()
            let turns = text.components(separatedBy: "\n\n")
            for (index, turn) in turns.enumerated() {
                if index > 0 { result.append(NSAttributedString(string: "\n\n", attributes: body)) }
                if let colon = turn.firstIndex(of: ":"),
                   isSpeakerPrefix(String(turn[..<colon]), label: label, names: knownNames) {
                    result.append(NSAttributedString(string: String(turn[...colon]), attributes: speaker))
                    result.append(NSAttributedString(string: String(turn[turn.index(after: colon)...]), attributes: body))
                } else {
                    result.append(NSAttributedString(string: turn, attributes: body))
                }
            }
            return result
        }

        private static func isSpeakerPrefix(_ prefix: String, label: String, names: Set<String>) -> Bool {
            if names.contains(prefix.trimmingCharacters(in: .whitespaces)) { return true }
            guard prefix.hasPrefix(label + " ") else { return false }
            let digits = prefix.dropFirst(label.count + 1)
            return !digits.isEmpty && digits.allSatisfy(\.isNumber)
        }
    }
}

final class ReadingTextView: NSTextView {
    override func layout() {
        super.layout()
        guard let clipWidth = enclosingScrollView?.contentSize.width else { return }
        let inset = max(0, (clipWidth - Layout.reading) / 2)
        if textContainerInset.width != inset {
            textContainerInset = NSSize(width: inset, height: Space.m)
        }
    }
}
