import Foundation

/// `Voce --doctor`: everything needed to debug an install, with no secrets.
enum Doctor {
    static func printReport() {
        let manager = FileManager.default
        let interface = VoceSettings.interfaceLanguage
        let profile = VoceSettings.activeProvider
        let kind = profile.kind

        print("Voce \(VoceVersion.full)")
        print("\(ProcessInfo.processInfo.operatingSystemVersionString)")
        #if arch(arm64)
        print("arch: arm64")
        #elseif arch(x86_64)
        print("arch: x86_64")
        #endif

        print("")
        print("provider: \(profile.providerName) (\(kind.rawValue))")
        print("key source: \(keySourceLabel(for: kind))")
        switch Secrets.source(for: kind) {
        case .environment, .file:
            let key = Secrets.apiKey(for: kind)
            print("key: \(key.isEmpty ? "missing" : Secrets.masked(key))")
        case .keychain:
            print("key: stored in Keychain")
        case .none:
            print("key: \(profile.requiresAPIKey ? "missing" : "not required")")
        }
        let envName = Secrets.environmentVariable(for: kind)
        print("environment: \(ProcessInfo.processInfo.environment[envName] == nil ? "not set" : "set")")
        print("key file: \(fileState(Secrets.keyFile(for: kind)))")

        print("")
        print("stt model: \(profile.sttDisplayName) (\(profile.sttModelID))")
        print("chat model: \(profile.chatModelID.isEmpty ? "disabled" : profile.chatModelID)")
        print("language: \(VoceSettings.language.displayName(for: interface))")
        print("cleanup: \(VoceSettings.cleanupEnabled ? "on" : "off")")
        print("interface: \(interface.displayName)")

        print("")
        print("ffmpeg: \(AudioConverter.hasFFmpeg ? "available" : "not installed (using afconvert)")")
        print("config: \(Glossary.configDirectory.path)")
        print("glossary: \(fileState(Glossary.file))")
        print("log: \(fileState(Log.logFileURL))")
        let archive = TranscriptArchive()
        print("history: \(archive.list().count) record(s) in \(archive.directory.path)")
        print("temp: \(manager.temporaryDirectory.path)")
        print("")
        print("stt endpoint: \(profile.transcriptionURL.absoluteString)")
        if let chatEndpoint = profile.chatEndpoint {
            print("chat endpoint: \(chatEndpoint.absoluteString)")
        }
    }

    private static func keySourceLabel(for kind: ProviderKind) -> String {
        switch Secrets.source(for: kind) {
        case .environment: "environment (\(Secrets.environmentVariable(for: kind)))"
        case .keychain: "Keychain"
        case .file: "file (\(Secrets.keyFile(for: kind).path))"
        case .none: "none"
        }
    }

    private static func fileState(_ url: URL) -> String {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path) else { return "missing (\(url.path))" }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(url.path) (\(size) bytes)"
    }
}
