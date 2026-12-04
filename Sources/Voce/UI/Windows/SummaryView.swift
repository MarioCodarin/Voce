import SwiftUI
import VoceKit

/// SwiftUI view for AI meeting summaries hosted in `SummaryWindowController`.
struct SummaryView: View {
    let fileName: String
    let rawSummary: String
    let isLoading: Bool
    let statusMessage: String
    let statusIsError: Bool
    let copiedFlash: Bool
    var onCopy: () -> Void
    var onRegenerate: () -> Void
    var onSaveMarkdown: () -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(fileName)
                    .font(VoceTheme.FontStyle.title)
                    .foregroundStyle(VoceTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Copy.summaryDisclaimer)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(VoceTheme.muted)
            }

            Divider().overlay(VoceTheme.hairline.opacity(0.4))

            ScrollView {
                if rawSummary.isEmpty && isLoading {
                    VStack(spacing: Space.m) {
                        ProgressView()
                            .controlSize(.small)
                        Text(Copy.summaryGenerating)
                            .font(VoceTheme.FontStyle.label)
                            .foregroundStyle(VoceTheme.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 280)
                } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            SummaryLineView(line: line)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.vertical, Space.s)
                }
            }

            Divider().overlay(VoceTheme.hairline.opacity(0.4))

            HStack(spacing: Space.s) {
                if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(statusIsError ? VoceTheme.accentText : VoceTheme.muted)
                        .lineLimit(1)
                }
                Spacer()
                Button(Copy.close, action: onClose)
                    .buttonStyle(VoceButtonStyle(accent: false))
                Button(Copy.summaryRegenerate, action: onRegenerate)
                    .buttonStyle(VoceButtonStyle(accent: false))
                    .disabled(isLoading)
                Button(Copy.summarySaveMarkdown, action: onSaveMarkdown)
                    .buttonStyle(VoceButtonStyle(accent: false))
                    .disabled(rawSummary.isEmpty)
                Button(copiedFlash ? Copy.copied : Copy.copy, action: onCopy)
                    .buttonStyle(VoceButtonStyle(accent: true))
                    .disabled(rawSummary.isEmpty)
            }
        }
        .padding(.horizontal, Space.xxl)
        .padding(.top, Space.xl)
        .padding(.bottom, Space.l)
        .background(VoceTheme.bg)
    }

    private var lines: [String] {
        rawSummary.components(separatedBy: "\n")
    }
}

private struct SummaryLineView: View {
    let line: String

    var body: some View {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            Spacer().frame(height: 4)
        } else if trimmed.hasPrefix("### ") {
            inlineText(String(trimmed.dropFirst(4)), font: VoceTheme.FontStyle.headline)
                .padding(.top, Space.xs)
        } else if trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
            let stripped = trimmed.hasPrefix("## ") ? String(trimmed.dropFirst(3)) : String(trimmed.dropFirst(2))
            inlineText(stripped, font: VoceTheme.FontStyle.title)
                .padding(.top, Space.s)
        } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text("•")
                    .font(VoceTheme.FontStyle.body)
                    .foregroundStyle(VoceTheme.accentText)
                inlineText(String(trimmed.dropFirst(2)), font: VoceTheme.FontStyle.body)
            }
            .padding(.leading, Space.xs)
        } else {
            inlineText(trimmed, font: VoceTheme.FontStyle.body)
        }
    }

    private func inlineText(_ raw: String, font: Font) -> Text {
        let parts = raw.components(separatedBy: "**")
        var combined = Text("")
        for (index, part) in parts.enumerated() where !part.isEmpty {
            let segment = Text(part)
                .font(index.isMultiple(of: 2) ? font : font.weight(.semibold))
                .foregroundColor(VoceTheme.ink)
            combined = combined + segment
        }
        return combined
    }
}
