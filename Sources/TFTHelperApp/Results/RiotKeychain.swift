import Foundation
import Security

/// Keeps the user's Riot API key in the login keychain, and nowhere else on
/// disk. Errors carry only a status code.
enum RiotKeychain {
    struct Failure: Error {
        let status: OSStatus
    }

    private static var item: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "com.shir0o.tft-helper.riot-api-key",
            kSecAttrAccount: "riot-api-key"
        ]
    }

    /// Asks only whether the item exists, so macOS never shows a prompt.
    static func hasKey() -> Bool {
        var query = item
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    /// Nil if there is none. May wait for the user to allow access, so it must
    /// not run on the main thread.
    static func read() throws -> String? {
        var query = item
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(data: data, encoding: .utf8)
    }

    /// Replaces the item instead of changing it, so that it always belongs to
    /// the version of the app that saved it last.
    static func save(_ key: String) throws {
        try delete()
        var attributes = item
        attributes[kSecAttrLabel] = "TFT Helper Riot API key"
        attributes[kSecValueData] = Data(key.utf8)
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    static func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
