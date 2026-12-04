import SwiftUI
import VoceKit

/// Second screen: animated waveform, progress bar, elapsed timer, cancel button, and batch queue.
struct WorkingScreen: View {
    let state: VoceAppState
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: Space.s) {
            Text(state.workingFileName)
                .font(VoceTheme.FontStyle.title)
                .foregroundStyle(VoceTheme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.bottom, Space.l)

            WaveformBarsView(
                barCount: 13,
                progress: state.workingProgress,
                isAnimating: true
            )
            .padding(.bottom, Space.s)

            Text(state.workingStatusText)
                .font(VoceTheme.FontStyle.headline)
                .foregroundStyle(VoceTheme.ink)
                .lineLimit(1)

            progressBar
                .frame(maxWidth: Layout.column)
                .padding(.vertical, Space.xs)

            TimelineView(.periodic(from: state.workingStartedAt, by: 1)) { context in
                let elapsed = max(0, Int(context.date.timeIntervalSince(state.workingStartedAt)))
                let time = String(format: "%d:%02d", elapsed / 60, elapsed % 60)
                let prefix = state.workingModelName.isEmpty ? "" : state.workingModelName + "  ·  "
                let detail = state.workingIsIndeterminate
                    ? "\(prefix)\(time)"
                    : "\(prefix)\(Int((state.workingProgress * 100).rounded()))%  ·  \(time)"
                Text(detail)
                    .font(VoceTheme.FontStyle.captionDigits)
                    .foregroundStyle(VoceTheme.muted)
            }

            Text(Copy.keepUsingMac)
                .font(VoceTheme.FontStyle.caption)
                .foregroundStyle(VoceTheme.muted)
                .padding(.bottom, Space.xl)

            Button(Copy.cancel, action: onCancel)
                .buttonStyle(VoceButtonStyle(accent: false))
                .keyboardShortcut(.escape, modifiers: [])
                .help(Copy.cancel + " (esc)")

            if state.queueItems.count > 1 {
                queueCard
                    .padding(.top, Space.l)
            }
        }
        .padding(.horizontal, Layout.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var progressBar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(VoceTheme.control)

                if state.workingIsIndeterminate {
                    IndeterminateSlide(width: geo.size.width)
                } else {
                    Capsule(style: .continuous)
                        .fill(VoceTheme.accent)
                        .frame(width: max(6, geo.size.width * min(max(state.workingProgress, 0), 1)))
                        .animation(Motion.reduced ? nil : .easeOut(duration: Motion.standard), value: state.workingProgress)
                }
            }
            .clipShape(Capsule(style: .continuous))
        }
        .frame(height: 5)
    }

    private var queueCard: some View {
        let queue = state.queueItems
        let active = queue.firstIndex { $0.state == .active } ?? 0
        let start = max(0, min(active - 1, max(0, queue.count - 4)))
        let end = min(queue.count, start + 4)

        return VoceCard(padding: Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                if start > 0 {
                    Text("…")
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
                ForEach(start..<end, id: \.self) { idx in
                    let item = queue[idx]
                    HStack(spacing: Space.s) {
                        Image(systemName: symbol(for: item.state))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(color(for: item.state))
                            .frame(width: 14)

                        Text(item.name)
                            .font(item.state == .active ? VoceTheme.FontStyle.labelStrong : VoceTheme.FontStyle.caption)
                            .foregroundStyle(item.state == .active ? VoceTheme.ink : VoceTheme.muted)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer()

                        Text("\(idx + 1)")
                            .font(VoceTheme.FontStyle.captionDigits)
                            .foregroundStyle(VoceTheme.muted.opacity(0.7))
                    }
                }
                if end < queue.count {
                    Text(Copy.queueMore(queue.count - end))
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
            }
        }
        .frame(width: 360)
    }

    private func symbol(for state: QueueItem.State) -> String {
        switch state {
        case .pending: "circle"
        case .active: "waveform"
        case .done: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        }
    }

    private func color(for state: QueueItem.State) -> Color {
        switch state {
        case .pending: VoceTheme.muted.opacity(0.55)
        case .active: VoceTheme.accent
        case .done: VoceTheme.muted
        case .failed: VoceTheme.accentText
        }
    }
}

private struct IndeterminateSlide: View {
    let width: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: Motion.reduced)) { context in
            let segWidth = max(24, width * 0.3)
            let offset: CGFloat = {
                guard !Motion.reduced else { return width * 0.35 }
                let period = 1.3
                let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                let eased = 0.5 - 0.5 * cos(t * .pi * 2)
                return eased * max(0, width - segWidth)
            }()
            Capsule(style: .continuous)
                .fill(VoceTheme.accent)
                .frame(width: segWidth)
                .offset(x: offset)
        }
    }
}
