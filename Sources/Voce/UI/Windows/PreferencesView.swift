import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VoceKit

/// Tabbed SwiftUI Preferences screen hosted inside `PreferencesWindowController`.
struct PreferencesView: View {
    enum Tab: Hashable {
        case provider
        case transcription
        case history
        case advanced
    }

    @Bindable var draft: ProviderDraft
    var onClose: () -> Void

    @State private var selectedTab: Tab = .provider
    @State private var language: TranscriptionLanguage = VoceSettings.language
    @State private var cleanupEnabled: Bool = VoceSettings.cleanupEnabled
    @State private var interfaceLanguage: InterfaceLanguage = VoceSettings.interfaceLanguage
    @State private var historyEnabled: Bool = VoceSettings.historyEnabled
    @State private var historyCount: Int = TranscriptArchive().list().count
    @State private var menuBarEnabled: Bool = VoceSettings.menuBarEnabled
    @State private var globalShortcut: GlobalShortcut = VoceSettings.globalShortcut
    @State private var glossaryText: String = ""
    @State private var glossaryStatus: String = ""
    @State private var glossaryUnreadable = false
    @State private var saveStatus = ""
    @State private var saveIsError = false
    @State private var showClearHistoryAlert = false

    var body: some View {
        VStack(spacing: 0) {
            tabBar
                .padding(.horizontal, Space.xl)
                .padding(.top, Space.l)
                .padding(.bottom, Space.m)

            Divider().overlay(VoceTheme.hairline.opacity(0.4))

            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    switch selectedTab {
                    case .provider:
                        providerTab
                    case .transcription:
                        transcriptionTab
                    case .history:
                        historyTab
                    case .advanced:
                        advancedTab
                    }
                }
                .padding(Space.xl)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider().overlay(VoceTheme.hairline.opacity(0.4))

            footer
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.m)
        }
        .background(VoceTheme.bg)
        .onAppear { reloadAll() }
        .alert(Copy.clearHistoryConfirm, isPresented: $showClearHistoryAlert) {
            Button(Copy.clearHistory, role: .destructive) {
                TranscriptArchive().clear()
                historyCount = 0
                saveStatus = Copy.historyCleared
                saveIsError = false
                NotificationCenter.default.post(name: .voceHistoryChanged, object: nil)
            }
            Button(Copy.cancel, role: .cancel) {}
        } message: {
            Text(Copy.clearHistoryBody)
        }
    }

    // MARK: - Tab bar

    private var tabBar: some View {
        HStack(spacing: Space.s) {
            tabButton(.provider, symbol: "network", title: Copy.providerLabel)
            tabButton(.transcription, symbol: "waveform.and.magnifyingglass", title: Copy.sectionTranscription)
            tabButton(.history, symbol: "clock.arrow.circlepath", title: Copy.sectionHistory)
            tabButton(.advanced, symbol: "slider.horizontal.3", title: Copy.sectionAdvanced)
        }
    }

    private func tabButton(_ tab: Tab, symbol: String, title: String) -> some View {
        let active = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(VoceTheme.FontStyle.captionStrong)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(active ? Color.white : VoceTheme.ink)
            .padding(.horizontal, Space.m)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                    .fill(active ? VoceTheme.accent : VoceTheme.control)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tabs

    private var providerTab: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ProviderFormView(draft: draft, showRemoveButton: true, showModelPickerForOpenRouter: true)
            Text(Copy.keyHelp)
                .font(VoceTheme.FontStyle.caption)
                .foregroundStyle(VoceTheme.muted)
        }
    }

    private var transcriptionTab: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(Copy.audioLanguageLabel)
                        .font(VoceTheme.FontStyle.labelStrong)
                    Picker(Copy.audioLanguageLabel, selection: $language) {
                        ForEach(TranscriptionLanguage.allCases, id: \.self) { lang in
                            Text(lang.displayName(for: Copy.lang)).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: language) { _, newValue in
                        VoceSettings.language = newValue
                    }

                    Divider().overlay(VoceTheme.hairline.opacity(0.3))

                    Toggle(isOn: $cleanupEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Copy.cleanupLabel)
                                .font(VoceTheme.FontStyle.label)
                            Text(Copy.cleanupHelp)
                                .font(VoceTheme.FontStyle.caption)
                                .foregroundStyle(VoceTheme.muted)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .onChange(of: cleanupEnabled) { _, newValue in
                        VoceSettings.cleanupEnabled = newValue
                    }
                }
            }

            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(Copy.sectionGlossary)
                        .font(VoceTheme.FontStyle.headline)
                    Text(Copy.glossaryHelp)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)

                    TextEditor(text: $glossaryText)
                        .font(VoceTheme.FontStyle.label)
                        .frame(minHeight: 160)
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                .fill(Color(nsColor: .textBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                        .strokeBorder(VoceTheme.hairline.opacity(0.45), lineWidth: 1)
                                )
                        )

                    if !glossaryStatus.isEmpty {
                        Text(glossaryStatus)
                            .font(VoceTheme.FontStyle.caption)
                            .foregroundStyle(glossaryUnreadable ? VoceTheme.accentText : VoceTheme.muted)
                    }

                    HStack(spacing: Space.s) {
                        Button(Copy.glossaryImport) { importGlossary() }
                            .buttonStyle(VoceLinkButtonStyle())
                        Button(Copy.glossaryExport) { exportGlossary() }
                            .buttonStyle(VoceLinkButtonStyle())
                        Spacer()
                        Button(Copy.glossaryReset) {
                            glossaryText = Glossary.bundledText() ?? ""
                            glossaryUnreadable = false
                            glossaryStatus = Copy.glossaryResetDone
                        }
                        .buttonStyle(VoceLinkButtonStyle())
                    }
                }
            }
        }
    }

    private var historyTab: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Toggle(isOn: $historyEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Copy.historyToggle)
                                .font(VoceTheme.FontStyle.label)
                            Text(Copy.historyHelp)
                                .font(VoceTheme.FontStyle.caption)
                                .foregroundStyle(VoceTheme.muted)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .onChange(of: historyEnabled) { _, newValue in
                        VoceSettings.historyEnabled = newValue
                        historyCount = TranscriptArchive().list().count
                    }

                    HStack {
                        Button(Copy.clearHistory) { showClearHistoryAlert = true }
                            .buttonStyle(VoceLinkButtonStyle())
                        Spacer()
                        Text(Copy.historyCount(historyCount))
                            .font(VoceTheme.FontStyle.captionDigits)
                            .foregroundStyle(VoceTheme.muted)
                    }
                }
            }

            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(Copy.sectionInterface)
                        .font(VoceTheme.FontStyle.headline)

                    Picker(Copy.interfaceLanguageLabel, selection: $interfaceLanguage) {
                        ForEach(InterfaceLanguage.allCases, id: \.self) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .onChange(of: interfaceLanguage) { _, newValue in
                        VoceSettings.interfaceLanguage = newValue
                    }

                    Text(Copy.interfaceRestart)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)

                    Divider().overlay(VoceTheme.hairline.opacity(0.3))

                    Toggle(isOn: $menuBarEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Copy.menuBarToggle)
                                .font(VoceTheme.FontStyle.label)
                            Text(Copy.menuBarHelp)
                                .font(VoceTheme.FontStyle.caption)
                                .foregroundStyle(VoceTheme.muted)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .onChange(of: menuBarEnabled) { _, newValue in
                        VoceSettings.menuBarEnabled = newValue
                    }

                    Picker(Copy.globalShortcutLabel, selection: $globalShortcut) {
                        ForEach(GlobalShortcut.allCases, id: \.self) { shortcut in
                            Text(shortcut.displayName(for: Copy.lang)).tag(shortcut)
                        }
                    }
                    .onChange(of: globalShortcut) { _, newValue in
                        VoceSettings.globalShortcut = newValue
                    }

                    Text(Copy.globalShortcutHelp)
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
            }
        }
    }

    private var advancedTab: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VoceCard(padding: Space.m) {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(Copy.privacyNote)
                        .font(VoceTheme.FontStyle.label)
                        .foregroundStyle(VoceTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: Space.s) {
                        Button(Copy.dataFolder) { openDataFolder() }
                            .buttonStyle(VoceLinkButtonStyle())
                        Button(Copy.openLog) { openLog() }
                            .buttonStyle(VoceLinkButtonStyle())
                        Button(Copy.clearLog) { clearLog() }
                            .buttonStyle(VoceLinkButtonStyle())
                        Spacer()
                        Button(Copy.reportProblem) {
                            NSWorkspace.shared.open(VoceLinks.issues)
                        }
                        .buttonStyle(VoceLinkButtonStyle())
                    }

                    Text("Voce \(VoceVersion.full) · macOS")
                        .font(VoceTheme.FontStyle.caption)
                        .foregroundStyle(VoceTheme.muted)
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: Space.s) {
            if !saveStatus.isEmpty {
                Text(saveStatus)
                    .font(VoceTheme.FontStyle.caption)
                    .foregroundStyle(saveIsError ? VoceTheme.accentText : VoceTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
            Button(Copy.close, action: onClose)
                .buttonStyle(VoceButtonStyle(accent: false))
            Button(Copy.save) { saveAll() }
                .buttonStyle(VoceButtonStyle(accent: true))
                .keyboardShortcut(.return, modifiers: [])
        }
    }

    // MARK: - Actions

    func reloadAll() {
        draft.reload()
        language = VoceSettings.language
        cleanupEnabled = VoceSettings.cleanupEnabled
        interfaceLanguage = VoceSettings.interfaceLanguage
        historyEnabled = VoceSettings.historyEnabled
        historyCount = TranscriptArchive().list().count
        menuBarEnabled = VoceSettings.menuBarEnabled
        globalShortcut = VoceSettings.globalShortcut
        saveStatus = ""
        saveIsError = false
        switch Glossary.read() {
        case .missing:
            glossaryText = ""
            glossaryUnreadable = false
            glossaryStatus = ""
        case .loaded(let text):
            glossaryText = text
            glossaryUnreadable = false
            glossaryStatus = ""
        case .unreadable:
            glossaryText = ""
            glossaryUnreadable = true
            glossaryStatus = Copy.glossaryUnreadable
        }
    }

    private func saveAll() {
        let (providerOK, providerMsg) = draft.save(requireCredentials: false)
        let blocked = glossaryUnreadable && glossaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let glossarySaved = blocked ? false : Glossary.store(text: glossaryText)
        if glossarySaved, case .loaded(let text) = Glossary.read() {
            glossaryText = text
            glossaryUnreadable = false
        }

        if !providerOK {
            saveStatus = providerMsg
            saveIsError = true
        } else if blocked {
            saveStatus = Copy.glossaryUnreadable
            saveIsError = true
        } else if !glossarySaved {
            saveStatus = Copy.saveGlossaryFailed
            saveIsError = true
        } else {
            saveStatus = providerMsg
            saveIsError = false
        }
        Log.info(.settings, "settings saved provider=\(draft.kind.rawValue) ok=\(providerOK) glossary=\(glossarySaved)")
        NotificationCenter.default.post(name: VoceSettings.didChange, object: nil)
    }

    private func importGlossary() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.plainText, .text]
        guard panel.runModal() == .OK, let url = panel.url,
              let contents = try? String(contentsOf: url, encoding: .utf8) else { return }
        glossaryText = contents
        glossaryUnreadable = false
        glossaryStatus = ""
    }

    private func exportGlossary() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "glossary.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try glossaryText.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            glossaryStatus = Copy.saveGlossaryFailed
        }
    }

    private func openDataFolder() {
        try? FileManager.default.createDirectory(at: Glossary.configDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Glossary.configDirectory)
    }

    private func openLog() {
        let manager = FileManager.default
        if manager.fileExists(atPath: Log.logFileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([Log.logFileURL])
        } else {
            try? manager.createDirectory(at: Log.logFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            NSWorkspace.shared.open(Log.logFileURL.deletingLastPathComponent())
        }
    }

    private func clearLog() {
        Log.clearFileLog()
        Log.startFileLogging()
        Log.info(.settings, "log cleared from Settings")
        saveStatus = Copy.saved
        saveIsError = false
    }
}
