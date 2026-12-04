import SwiftUI
import VoceKit

/// First-run welcome sheet hosted inside `OnboardingWindowController`.
struct OnboardingView: View {
    let pendingFileName: String?
    @Bindable var draft: ProviderDraft
    var onFinish: () -> Void
    var onSkip: () -> Void

    @State private var language: TranscriptionLanguage = VoceSettings.language
    @State private var historyEnabled: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let icon = Assets.icon() {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 60, height: 60)
                            .shadow(color: Color.black.opacity(0.15), radius: 8, y: 3)
                            .padding(.bottom, Space.xs)
                    }

                    Text(Copy.onboardingHeadline)
                        .font(VoceTheme.FontStyle.display)
                        .foregroundStyle(VoceTheme.ink)

                    Text(Copy.onboardingBody)
                        .font(VoceTheme.FontStyle.label)
                        .foregroundStyle(VoceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    if let pendingFileName {
                        Text(Copy.onboardingPending(pendingFileName))
                            .font(VoceTheme.FontStyle.captionStrong)
                            .foregroundStyle(VoceTheme.accentText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    ProviderFormView(draft: draft, showRemoveButton: false, showModelPickerForOpenRouter: true)
                        .padding(.top, Space.xs)

                    VoceCard(padding: Space.m) {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Text(Copy.onboardingLanguage)
                                .font(VoceTheme.FontStyle.labelStrong)
                            Picker(Copy.onboardingLanguage, selection: $language) {
                                ForEach(TranscriptionLanguage.allCases, id: \.self) { lang in
                                    Text(lang.displayName(for: Copy.lang)).tag(lang)
                                }
                            }
                            .labelsHidden()

                            Toggle(isOn: $historyEnabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Copy.onboardingHistory)
                                        .font(VoceTheme.FontStyle.label)
                                    Text(Copy.onboardingHistoryHelp)
                                        .font(VoceTheme.FontStyle.caption)
                                        .foregroundStyle(VoceTheme.muted)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }

                    Text(Copy.onboardingPrivacy)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Space.xxl)
                .padding(.vertical, Space.xl)
            }

            Divider().overlay(VoceTheme.hairline.opacity(0.4))

            HStack {
                Button(Copy.onboardingSkip, action: onSkip)
                    .buttonStyle(VoceLinkButtonStyle(tint: VoceTheme.muted))
                Spacer()
                Button(Copy.onboardingStart) { start() }
                    .buttonStyle(VoceButtonStyle(accent: true))
                    .keyboardShortcut(.return, modifiers: [])
            }
            .padding(.horizontal, Space.xxl)
            .padding(.vertical, Space.l)
        }
        .background(VoceTheme.bg)
        .onAppear { draft.reload() }
    }

    private func start() {
        let (ok, _) = draft.save(requireCredentials: true)
        guard ok else { return }
        VoceSettings.language = language
        VoceSettings.historyEnabled = historyEnabled
        onFinish()
    }
}
