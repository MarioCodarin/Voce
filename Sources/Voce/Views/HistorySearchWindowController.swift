import AppKit
import Observation
import SwiftUI
import VoceKit

@MainActor
@Observable
private final class HistorySearchState {
    var query = ""
    var hits: [TranscriptSearchHit] = []
    var statusText = Copy.historySearchHint
}

/// Local search across the archived transcripts. Reading at most 100 small JSON files is
/// done off the main thread; the UI only keeps the result rows.
@MainActor
final class HistorySearchWindowController: NSWindowController {
    var onOpen: ((UUID) -> Void)?

    private let archive = TranscriptArchive()
    private let state = HistorySearchState()
    private var searchTask: Task<Void, Never>?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 540),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.historySearchTitle
        window.minSize = NSSize(width: 480, height: 360)
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let root = HistorySearchHostView(
            state: state,
            onQueryChange: { [weak self] in self?.refresh() },
            onOpen: { [weak self] id in
                self?.onOpen?(id)
                self?.window?.orderOut(nil)
            }
        )
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        refresh()
    }

    private func refresh() {
        searchTask?.cancel()
        let query = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        state.statusText = query.isEmpty ? Copy.historySearchHint : Copy.historySearchSearching
        let archive = self.archive

        searchTask = Task { [weak self] in
            let hits = await Task.detached {
                if query.isEmpty {
                    return archive.list().prefix(30).map {
                        TranscriptSearchHit(summary: $0, snippet: "")
                    }
                }
                return archive.search(query)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.state.hits = Array(hits)
            if hits.isEmpty {
                self.state.statusText = query.isEmpty ? Copy.historySearchEmpty : Copy.historySearchNoResults
            } else {
                self.state.statusText = Copy.historySearchCount(hits.count)
            }
        }
    }
}

private struct HistorySearchHostView: View {
    @Bindable var state: HistorySearchState
    var onQueryChange: () -> Void
    var onOpen: (UUID) -> Void

    var body: some View {
        HistorySearchView(
            query: $state.query,
            hits: state.hits,
            statusText: state.statusText,
            onOpen: onOpen
        )
        .onChange(of: state.query) { _, _ in onQueryChange() }
    }
}
