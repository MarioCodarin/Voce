import AppKit
import SwiftUI
import VoceKit

/// First screen: brand bar, interactive provider/model status pill, drop zone, and recent transcripts.
struct IdleScreen: View {
    let state: VoceAppState
    let actions: VoceActions

    @State private var hoveringDropZone = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            topBar
            dropZone
            if let banner = state.idleBanner {
                BannerView(banner: banner)
            }
            if state.historyEnabled {
                recentSection
            }
        }
        .padding(.horizontal, Layout.side)
        .padding(.top, Layout.top - 8)
        .padding(.bottom, Layout.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var topBar: some View {
        HStack(spacing: Space.m) {
            HStack(spacing: 6) {
                Text(Copy.appName)
                    .font(VoceTheme.FontStyle.headline)
                    .foregroundStyle(VoceTheme.ink)
                Circle()
                    .fill(VoceTheme.accent)
                    .frame(width: 6, height: 6)
            }

            StatusPill(
                text: Copy.idleStatus(
                    providerName: state.providerName,
                    modelName: state.modelName,
                    language: VoceSettings.language
                ),
                isReady: state.hasCredentials,
                action: actions.openSettings
            )

            Spacer()

            Button(action: actions.openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(VoceTheme.muted)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Copy.settings + " (⌘,)")
            .accessibilityLabel(Copy.settings)
        }
    }

    private var dropZone: some View {
        let targeted = state.isDropTargeted
        return Button(action: {
            if state.hasCredentials {
                actions.chooseFile()
            } else {
                actions.openSetup()
            }
        }) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                    .fill(targeted ? VoceTheme.accentWashStrong : VoceTheme.surface)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .opacity(0.45)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)
                            .strokeBorder(
                                targeted ? VoceTheme.accent : VoceTheme.hairline.opacity(hoveringDropZone ? 0.85 : 0.45),
                                style: StrokeStyle(
                                    lineWidth: targeted ? 2 : 1,
                                    dash: targeted ? [] : (state.hasCredentials ? [6, 5] : [])
                                )
                            )
                    )

                VStack(spacing: Space.s) {
                    if let icon = Assets.icon() {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 72, height: 72)
                            .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
                            .padding(.bottom, Space.s)
                    }

                    Text(targeted && state.hasCredentials ? Copy.dropHere : (state.hasCredentials ? Copy.idleTitle : Copy.setupTitle))
                        .font(state.hasCredentials ? VoceTheme.FontStyle.display : VoceTheme.FontStyle.title)
                        .foregroundStyle(VoceTheme.ink)
                        .multilineTextAlignment(.center)

                    Text(state.hasCredentials ? Copy.idleSubtitle : Copy.setupBody)
                        .font(VoceTheme.FontStyle.label)
                        .foregroundStyle(VoceTheme.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)

                    if !state.hasCredentials {
                        Button(Copy.setupButton, action: actions.openSetup)
                            .buttonStyle(VoceButtonStyle(accent: true))
                            .padding(.top, Space.m)
                    } else {
                        Text(Copy.idleMeta)
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(VoceTheme.muted.opacity(0.85))
                            .padding(.top, Space.s)
                    }
                }
                .padding(Space.xl)
            }
            .frame(maxWidth: .infinity, minHeight: 290, maxHeight: .infinity)
            .scaleEffect(targeted && !Motion.reduced ? 0.992 : 1.0)
            .animation(Motion.reduced ? nil : .easeOut(duration: Motion.quick), value: targeted)
        }
        .buttonStyle(.plain)
        .onHover { hoveringDropZone = $0 }
        .accessibilityLabel(state.hasCredentials ? Copy.idleTitle : Copy.setupTitle)
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(Copy.recentTitle)
                    .font(VoceTheme.FontStyle.headline)
                    .foregroundStyle(VoceTheme.ink)
                Spacer()
                if !state.recent.isEmpty {
                    Text("\(state.recent.count)")
                        .font(VoceTheme.FontStyle.captionDigits)
                        .foregroundStyle(VoceTheme.muted)
                }
            }

            if state.recent.isEmpty {
                Text(Copy.recentEmpty)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)
            } else {
                VoceCard(padding: 6) {
                    VStack(spacing: 2) {
                        ForEach(Array(state.recent.prefix(4))) { summary in
                            RecentRowButton(summary: summary) {
                                actions.openRecent(summary)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct RecentRowButton: View {
    let summary: TranscriptSummary
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Space.m) {
                Image(systemName: "waveform")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VoceTheme.accentText)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    Text(summary.sourceName)
                        .font(VoceTheme.FontStyle.labelStrong)
                        .foregroundStyle(VoceTheme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text([
                        Copy.relativeDate(summary.createdAt),
                        Copy.wordCount(summary.wordCount),
                        Copy.duration(summary.durationSeconds)
                    ].joined(separator: "  ·  "))
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)
                    .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(hovering ? VoceTheme.accentText : VoceTheme.muted.opacity(0.6))
            }
            .padding(.horizontal, Space.m)
            .frame(height: 44)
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
