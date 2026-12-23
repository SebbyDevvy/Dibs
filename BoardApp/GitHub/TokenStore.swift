import Foundation
import Security

/// Keeps the sign-in token in the Keychain, on this device only.
nonisolated struct TokenStore: Sendable {
    struct Failure: LocalizedError {
        var status: OSStatus
        var errorDescription: String? {
            let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
            return "Couldn't save your sign-in to the Keychain: \(reason)"
        }
    }

    var service = (Bundle.main.bundleIdentifier ?? "BoardApp") + ".github"

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "token"]
    }

    func load() -> String? {
        var result: CFTypeRef?
        let query = query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ token: String) throws {
        delete()
        let item = query.merging([
            kSecValueData: Data(token.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() { SecItemDelete(query as CFDictionary) }
}
