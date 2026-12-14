import Foundation
import Security
import Matter

/// A single Keychain item contains the fabric's opaque SDK values and signing identity.
/// Matter calls MTRStorage synchronously on its own queue.
final class FabricStorage: NSObject, MTRStorage {
    private struct Vault: Codable {
        var items: [String: Data] = [:]
        var imported = false
    }
    private let lock = NSLock()
    private var vault = Vault()
    private var ready = false
    private let service = "local.socketinfo.fabric"
    private let vaultName = "controller-v2"

    private func query(_ account: String? = nil) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        if let account { query[kSecAttrAccount] = account }
        return query
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private func keychainValue(_ name: String) throws -> Data? {
        var request = query(name)
        request[kSecReturnData] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = item as? Data else { throw DiagnosticError("Unexpected Keychain item type.") }
        return data
    }

    private func save(_ updated: Vault) throws {
        let data = try PropertyListEncoder().encode(updated)
        var item = query(vaultName)
        let status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            item[kSecValueData] = data
            item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else { try check(status) }
        vault = updated
    }

    // The diagnostic build used the classic macOS login keychain. Its interaction
    // switch is process-wide. Only prepare(), before Matter starts, enables a
    // single explicitly requested approval. Runtime SDK reads use the cached vault.
    @MainActor func prepare(approveOne: Bool = false) throws -> Int {
        try lock.withLock {
            if ready { return 0 }
            #if os(iOS)
            if let stored = try keychainValue(vaultName) {
                vault = try PropertyListDecoder().decode(Vault.self, from: stored)
            }
            ready = true
            return 0
            #else
            try check(SecKeychainSetUserInteractionAllowed(false))
            if let stored = try keychainValue(vaultName) {
                vault = try PropertyListDecoder().decode(Vault.self, from: stored)
                if vault.imported { ready = true; return 0 }
            }
            var list = query()
            list[kSecMatchLimit] = kSecMatchLimitAll
            list[kSecReturnAttributes] = true
            var result: CFTypeRef?
            let status = SecItemCopyMatching(list as CFDictionary, &result)
            if status != errSecItemNotFound { try check(status) }
            let names = (result as? [[String: Any]] ?? []).compactMap { $0[kSecAttrAccount as String] as? String }
                .filter { $0 != vaultName }.sorted()
            var staged = vault
            var blocked: [String] = []
            for name in names where staged.items[name] == nil {
                do {
                    guard let data = try keychainValue(name) else { throw DiagnosticError("Fabric item disappeared during import.") }
                    staged.items[name] = data
                } catch let error as NSError where error.domain == NSOSStatusErrorDomain &&
                    [errSecInteractionNotAllowed, errSecAuthFailed].contains(OSStatus(error.code)) {
                    blocked.append(name)
                }
            }
            // The local fabric CA can reissue this controller's operational
            // certificate. Recover only the original signer/IPK and public root
            // if the old SDK cache needs separate Keychain approvals.
            let recover = !blocked.isEmpty && names.contains("identity") && names.contains("mtr.f/1/r")
            if recover { blocked = blocked.filter { $0 == "identity" || $0 == "mtr.f/1/r" } }
            if approveOne, let name = blocked.first {
                try check(SecKeychainSetUserInteractionAllowed(true))
                defer { SecKeychainSetUserInteractionAllowed(false) }
                if let data = try keychainValue(name) {
                    staged.items[name] = data
                    blocked.removeFirst()
                }
            }
            if recover && blocked.isEmpty {
                guard let identity = staged.items["identity"], identity.count == 48,
                      let root = staged.items["mtr.f/1/r"],
                      let certificate = MTRCertificates.convertMatterCertificate(root) else {
                    throw DiagnosticError("Cannot restore the original fabric identity and root certificate.")
                }
                staged.items = ["identity": identity, "restoredRoot": certificate]
                if names.contains("commissioned") { staged.items["commissioned"] = Data([1]) }
            }
            staged.imported = blocked.isEmpty
            try save(staged)
            ready = staged.imported
            return blocked.count
            #endif
        }
    }

    func read(_ key: String) throws -> Data? {
        try lock.withLock {
            guard ready else { throw DiagnosticError("Finish importing the diagnostic fabric in Settings.") }
            return vault.items[key]
        }
    }

    func put(_ value: Data, key: String) throws {
        try lock.withLock {
            guard ready else { throw DiagnosticError("Keychain fabric is unavailable.") }
            var updated = vault
            updated.items[key] = value
            try save(updated)
        }
    }

    func storageData(forKey key: String) -> Data? { try? read("mtr." + key) }
    func setStorageData(_ value: Data, forKey key: String) -> Bool {
        do { try put(value, key: "mtr." + key); return true } catch { return false }
    }
    func removeStorageData(forKey key: String) -> Bool {
        lock.withLock {
            var updated = vault
            guard ready, updated.items.removeValue(forKey: "mtr." + key) != nil else { return false }
            do { try save(updated); return true } catch { return false }
        }
    }
}
