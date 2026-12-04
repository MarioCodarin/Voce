import SwiftUI

/// Inline rounded status/error banner with icon and optional action button.
struct BannerView: View {
    let banner: VoceAppState.BannerState

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)

            Text(banner.message)
                .font(VoceTheme.FontStyle.label)
                .foregroundStyle(VoceTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let actionTitle = banner.actionTitle, let action = banner.action {
                Button(actionTitle, action: action)
                    .buttonStyle(VoceButtonStyle(accent: false, compact: true))
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(VoceTheme.accentWash)
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .strokeBorder(tint.opacity(0.35), lineWidth: 1)
                )
        )
    }

    private var tint: Color {
        switch banner.style {
        case .error: VoceTheme.accentText
        case .info: VoceTheme.muted
        case .success: VoceTheme.accentText
        }
    }

    private var symbol: String {
        switch banner.style {
        case .error: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        }
    }
}
