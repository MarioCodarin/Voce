import SwiftUI

/// SwiftUI form for renaming speakers and optionally adding names to the glossary.
struct SpeakerRenameView: View {
    let indices: [Int]
    @State var names: [Int: String]
    @State var addToGlossary = true
    var onCancel: () -> Void
    var onSave: ([Int: String], Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(Copy.speakerSheetTitle)
                .font(VoceTheme.FontStyle.title)
                .foregroundStyle(VoceTheme.ink)

            Text(Copy.speakerSheetBody)
                .font(VoceTheme.FontStyle.label)
                .foregroundStyle(VoceTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(spacing: Space.s) {
                    ForEach(indices, id: \.self) { index in
                        HStack(spacing: Space.m) {
                            Text(Copy.speakerLabel(index))
                                .font(VoceTheme.FontStyle.labelStrong)
                                .foregroundStyle(VoceTheme.muted)
                                .frame(width: 105, alignment: .leading)

                            TextField(Copy.speakerPlaceholder, text: Binding(
                                get: { names[index] ?? "" },
                                set: { names[index] = $0 }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .font(VoceTheme.FontStyle.label)
                        }
                    }
                }
            }
            .frame(maxHeight: 360)

            Toggle(isOn: $addToGlossary) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Copy.glossaryAddNames)
                        .font(VoceTheme.FontStyle.label)
                    Text(Copy.glossaryAddHelp)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
            }
            .toggleStyle(.checkbox)

            HStack {
                Spacer()
                Button(Copy.cancel, action: onCancel)
                    .buttonStyle(VoceButtonStyle(accent: false))
                    .keyboardShortcut(.escape, modifiers: [])
                Button(Copy.save) {
                    var cleaned: [Int: String] = [:]
                    for (index, value) in names {
                        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { cleaned[index] = trimmed }
                    }
                    onSave(cleaned, addToGlossary)
                }
                .buttonStyle(VoceButtonStyle(accent: true))
                .keyboardShortcut(.return, modifiers: [])
            }
        }
        .padding(Space.xl)
        .background(VoceTheme.bg)
    }
}
