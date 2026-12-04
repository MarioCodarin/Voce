import AppKit
import SwiftUI

/// SwiftUI design tokens bridging `Palette`, `Space`, `Radius`, and `Typo`.
enum VoceTheme {
    static let bg = Color(nsColor: Palette.bg)
    static let ink = Color(nsColor: Palette.ink)
    static let muted = Color(nsColor: Palette.muted)
    static let hairline = Color(nsColor: Palette.hairline)
    static let surface = Color(nsColor: Palette.surface)
    static let surfaceRaised = Color(nsColor: Palette.surfaceRaised)
    static let control = Color(nsColor: Palette.control)

    static let accent = Color(nsColor: Palette.accent)
    static let accentText = Color(nsColor: Palette.accentText)
    static let accentWash = Color(nsColor: Palette.accentWash)
    static let accentWashStrong = Color(nsColor: Palette.accentWashStrong)

    enum FontStyle {
        static let display = Font.system(size: 28, weight: .semibold, design: .rounded)
        static let title = Font.system(size: 19, weight: .semibold, design: .rounded)
        static let headline = Font.system(size: 15, weight: .semibold, design: .rounded)
        static let body = Font.system(size: 15, weight: .regular)
        static let label = Font.system(size: 13, weight: .regular)
        static let labelStrong = Font.system(size: 13, weight: .medium)
        static let caption = Font.system(size: 12, weight: .regular)
        static let captionStrong = Font.system(size: 12, weight: .medium)
        static let captionDigits = Font.system(size: 12, weight: .regular).monospacedDigit()
        static let mono = Font.system(size: 12, weight: .regular, design: .monospaced)
    }
}

/// Primary or secondary button style matching Voce's minimal terracotta aesthetic.
struct VoceButtonStyle: ButtonStyle {
    var accent: Bool = false
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(accent ? .system(size: 13, weight: .semibold) : VoceTheme.FontStyle.labelStrong)
            .foregroundStyle(accent ? Color.white : VoceTheme.ink)
            .padding(.horizontal, compact ? Space.m : Space.l)
            .frame(height: compact ? 26 : 30)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(backgroundColor(pressed: configuration.isPressed))
            )
            .contentShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .scaleEffect(configuration.isPressed && !Motion.reduced ? 0.98 : 1.0)
            .animation(Motion.reduced ? nil : .easeOut(duration: Motion.quick), value: configuration.isPressed)
    }

    private func backgroundColor(pressed: Bool) -> Color {
        if accent {
            return pressed ? VoceTheme.accent.opacity(0.82) : VoceTheme.accent
        }
        return pressed ? VoceTheme.ink.opacity(0.16) : VoceTheme.control
    }
}

/// Quiet terracotta link-style button for tertiary actions.
struct VoceLinkButtonStyle: ButtonStyle {
    var tint: Color = VoceTheme.accentText
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(VoceTheme.FontStyle.captionStrong)
            .foregroundStyle(tint.opacity(configuration.isPressed ? 0.65 : 1.0))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hovering ? VoceTheme.accentWash : .clear)
            )
            .onHover { hovering = $0 }
            .contentShape(Rectangle())
    }
}

/// Subtle bordered card matching Voce's editorial look.
struct VoceCard<Content: View>: View {
    var cornerRadius: CGFloat = Radius.card
    var padding: CGFloat = Space.l
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(VoceTheme.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(VoceTheme.hairline.opacity(0.45), lineWidth: 1)
                    )
            )
    }
}
