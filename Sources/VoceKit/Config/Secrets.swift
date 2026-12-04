import Foundation
import Security

/// Resolves and stores provider API keys in macOS Keychain, environment variables, or local files.
///
/// Order per provider: environment variable -> Keychain item -> `~/.config/voce/<provider>.key`.
/// Keys are personal: they are never written to the repository, the logs or the transcript archive.
public enum Secrets {
    public static let environmentVariable = "VOCE_OPENROUTER_KEY"

    public static let configDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/voce", isDirectory: true)

    public static var keyFile: URL { keyFile(for: .openRouter) }

    private static let keychainService = "it.voce.openrouter"

    public enum Source: String, Sendable {
        case environment
        case keychain
        case file
        case none
    }

    // MARK: - Per-provider locations

    public static func environmentVariable(for kind: ProviderKind) -> String {
        switch kind {
        case .openRouter: "VOCE_OPENROUTER_KEY"
        case .customOpenAI: "VOCE_CUSTOM_API_KEY"
        case .azureFoundry: "VOCE_AZURE_API_KEY"
        }
    }

    public static func keyFile(for kind: ProviderKind) -> URL {
        switch kind {
        case .openRouter: configDirectory.appendingPathComponent("openrouter.key")
        case .customOpenAI: configDirectory.appendingPathComponent("custom.key")
        case .azureFoundry: configDirectory.appendingPathComponent("azure.key")
        }
    }

    private static func keychainAccount(for kind: ProviderKind) -> String {
        switch kind {
        case .openRouter: "openrouter"
        case .customOpenAI: "custom-openai"
        case .azureFoundry: "azure-foundry"
        }
    }

    // MARK: - Resolution

    /// OpenRouter key (kept for backward compatibility with existing call sites and tests).
    public static var openRouterKey: String {
        apiKey(for: .openRouter)
    }

    /// API key for the active provider in `VoceSettings`.
    public static var activeKey: String {
        apiKey(for: VoceSettings.providerKind)
    }

    /// API key for a given provider, or an empty string when none is configured.
    public static func apiKey(for kind: ProviderKind) -> String {
        if let value = environmentKey(for: kind) { return value }
        if let stored = storedKey(for: kind)?.trimmed, !stored.isEmpty { return stored }
        return fileKey(for: kind)
    }

    public static var hasKey: Bool {
        hasCredentials(for: VoceSettings.activeProvider)
    }

    public static func hasKey(for kind: ProviderKind) -> Bool {
        source(for: kind) != .none
    }

    /// True if the provider has a usable credential (or does not require one, e.g. local server)
    /// and its endpoints are configured.
    public static func hasCredentials(for profile: ProviderProfile) -> Bool {
        guard profile.isEndpointConfigured else { return false }
        if !profile.requiresAPIKey { return true }
        return source(for: profile.kind) != .none
    }

    /// Whether a Keychain item exists, without reading its secret.
    /// Attributes do not require the item's ACL, so this never shows a permission prompt.
    public static var hasStoredKey: Bool {
        hasStoredKey(for: VoceSettings.providerKind)
    }

    public static func hasStoredKey(for kind: ProviderKind) -> Bool {
        var query = keychainQuery(for: kind)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        // Never show the Keychain permission sheet just to draw a screen.
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUISkip
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Where the key in effect comes from for the active provider. Side-effect free.
    public static var source: Source {
        source(for: VoceSettings.providerKind)
    }

    public static func source(for kind: ProviderKind) -> Source {
        if environmentKey(for: kind) != nil { return .environment }
        if hasStoredKey(for: kind) { return .keychain }
        if !fileKey(for: kind).isEmpty { return .file }
        return .none
    }

    public static func masked(_ key: String) -> String {
        let trimmed = key.trimmed
        guard trimmed.count > 12 else { return trimmed.isEmpty ? "" : "••••" }
        return "\(trimmed.prefix(9))…\(trimmed.suffix(4))"
    }

    /// Removes the Keychain item and optional key file for `kind`.
    @discardableResult
    public static func clear(for kind: ProviderKind = .openRouter) -> Bool {
        let keychainOK = store(key: "", for: kind)
        var fileOK = true
        let file = keyFile(for: kind)
        if FileManager.default.fileExists(atPath: file.path) {
            do { try FileManager.default.removeItem(at: file) } catch { fileOK = false }
        }
        Log.notice(.settings, "key cleared provider=\(kind.rawValue) keychain=\(keychainOK ? "ok" : "failed") file=\(fileOK ? "ok" : "failed")")
        return keychainOK && fileOK
    }

    /// Cheap shape check before saving. OpenRouter keys start with `sk-or-`.
    public static func isPlausible(_ key: String, for kind: ProviderKind = .openRouter) -> Bool {
        let trimmed = key.trimmed
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        switch kind {
        case .openRouter:
            return trimmed.hasPrefix("sk-or-") && trimmed.count >= 30
        case .customOpenAI, .azureFoundry:
            return trimmed.count >= 8
        }
    }
}

// MARK: - Keychain

extension Secrets {
    private static func keychainQuery(for kind: ProviderKind) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: keychainService,
         kSecAttrAccount as String: keychainAccount(for: kind)]
    }

    /// The key saved in the Keychain from Settings, if any.
    public static var storedKey: String? {
        storedKey(for: .openRouter)
    }

    public static func storedKey(for kind: ProviderKind) -> String? {
        var query = keychainQuery(for: kind)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves `key` in the Keychain; an empty string removes it. Returns false on failure.
    @discardableResult
    public static func store(key: String, for kind: ProviderKind = .openRouter) -> Bool {
        let trimmed = key.trimmed
        let query = keychainQuery(for: kind)
        guard !trimmed.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            let ok = status == errSecSuccess || status == errSecItemNotFound
            if ok { Log.info(.settings, "key removed from Keychain provider=\(kind.rawValue)") }
            return ok
        }
        // Update in place so a failed write never destroys the existing key.
        let data = Data(trimmed.utf8)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let ok = SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
            Log.info(.settings, ok ? "key saved to Keychain provider=\(kind.rawValue)" : "key save failed provider=\(kind.rawValue)")
            return ok
        }
        Log.info(.settings, update == errSecSuccess ? "key updated in Keychain provider=\(kind.rawValue)" : "key update failed provider=\(kind.rawValue)")
        return update == errSecSuccess
    }
}

// MARK: - Files and environment

private extension Secrets {
    static func environmentKey(for kind: ProviderKind) -> String? {
        let envVar = environmentVariable(for: kind)
        guard let value = ProcessInfo.processInfo.environment[envVar]?.trimmed,
              !value.isEmpty else { return nil }
        return value
    }

    static func fileKey(for kind: ProviderKind) -> String {
        guard let contents = try? String(contentsOf: keyFile(for: kind), encoding: .utf8) else { return "" }
        return contents.split(whereSeparator: \.isNewline).first.map { String($0).trimmed } ?? ""
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
