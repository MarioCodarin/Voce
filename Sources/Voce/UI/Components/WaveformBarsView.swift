import SwiftUI

/// Signature 13-bar animated waveform rendered smoothly on a GPU-friendly timeline.
struct WaveformBarsView: View {
    var barCount: Int = 13
    var progress: Double = 0
    var isAnimating: Bool = false

    private static let pattern: [CGFloat] = [0.55, 0.85, 1.0, 0.7, 0.45, 0.8, 0.6, 1.0, 0.5, 0.75, 0.9, 0.55, 0.7]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isAnimating || Motion.reduced)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<barCount, id: \.self) { index in
                    let scale = barScale(index: index, time: time)
                    let reached = Double(index + 1) / Double(max(barCount, 1)) <= progress
                    Capsule(style: .continuous)
                        .fill(reached || isAnimating ? VoceTheme.accent : VoceTheme.muted.opacity(0.38))
                        .frame(width: 4, height: 34 * scale)
                }
            }
            .frame(height: 34)
        }
        .accessibilityHidden(true)
    }

    private func barScale(index: Int, time: TimeInterval) -> CGFloat {
        let resting = Self.pattern[index % Self.pattern.count]
        guard isAnimating, !Motion.reduced else { return resting }
        let speed = 3.2 + Double(index % 4) * 0.45
        let phase = Double(index) * 0.55
        let wave = (sin(time * speed + phase) + 1.0) * 0.5
        return 0.32 + 0.68 * wave
    }
}
