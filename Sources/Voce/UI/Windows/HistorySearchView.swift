import SwiftUI
import VoceKit

/// Local transcript archive search view hosted inside `HistorySearchWindowController`.
struct HistorySearchView: View {
    @Binding var query: String
    let hits: [TranscriptSearchHit]
    let statusText: String
    var onOpen: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(VoceTheme.muted)
                TextField(Copy.historySearchPlaceholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(VoceTheme.FontStyle.body)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(VoceTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(VoceTheme.control)
            )

            Text(statusText)
                .font(VoceTheme.FontStyle.caption)
                .foregroundStyle(VoceTheme.muted)
                .lineLimit(1)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(hits, id: \.summary.id) { hit in
                        SearchHitRow(hit: hit) {
                            onOpen(hit.summary.id)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.l)
        .background(VoceTheme.bg)
    }
}

private struct SearchHitRow: View {
    let hit: TranscriptSearchHit
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(hit.summary.sourceName)
                            .font(VoceTheme.FontStyle.labelStrong)
                            .foregroundStyle(VoceTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(Copy.relativeDate(hit.summary.createdAt))
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(VoceTheme.muted)
                    }

                    if !hit.snippet.isEmpty {
                        Text(hit.snippet)
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(VoceTheme.muted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(hovering ? VoceTheme.accentText : VoceTheme.muted.opacity(0.6))
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(hovering ? VoceTheme.control : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
