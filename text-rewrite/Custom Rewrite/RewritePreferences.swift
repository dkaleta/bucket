import Foundation
import Security

enum RewritePreferences {
    static let defaultModel = "gpt-6-luna"
    static let defaultPrompt = "Rewrite this as a clear, concise Linear issue. Preserve the technical details, names, identifiers, and the author’s tone. Return only the rewritten text."

    static var model: String {
        get { UserDefaults.standard.string(forKey: "rewriteModel") ?? defaultModel }
        set { UserDefaults.standard.set(newValue, forKey: "rewriteModel") }
    }

    static var prompt: String {
        get { UserDefaults.standard.string(forKey: "rewritePrompt") ?? defaultPrompt }
        set { UserDefaults.standard.set(newValue, forKey: "rewritePrompt") }
    }
}

enum APIKeychain {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.customrewrite.macos",
            kSecAttrAccount as String: "OpenAI API key"
        ]
    }

    static func hasKey() throws -> Bool {
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecItemNotFound { return false }
        try check(status)
        return true
    }

    static func read() throws -> String? {
        var lookup = query
        lookup[kSecReturnData as String] = true

        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw KeychainError(status: errSecDecode)
        }
        return key
    }

    static func save(_ key: String) throws {
        let data = Data(key.utf8)
        let changes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound {
            try check(status)
        }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private struct KeychainError: LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            "Custom Rewrite couldn’t access the API key in Keychain (error \(status))."
        }
    }
}
