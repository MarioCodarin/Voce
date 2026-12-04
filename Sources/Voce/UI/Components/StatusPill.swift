import SwiftUI

/// Interactive status capsule showing active language, provider, and model.
struct StatusPill: View {
    let text: String
    let isReady: Bool
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isReady ? VoceTheme.accent : VoceTheme.muted)
                    .frame(width: 6, height: 6)

                Text(text)
                    .font(VoceTheme.FontStyle.captionStrong)
                    .foregroundStyle(hovering ? VoceTheme.ink : VoceTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(hovering ? VoceTheme.ink.opacity(0.10) : VoceTheme.control)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(VoceTheme.hairline.opacity(hovering ? 0.5 : 0.25), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(Copy.settings + " (⌘,)")
    }
}
