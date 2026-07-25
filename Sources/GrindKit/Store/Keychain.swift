import Foundation
import Security

/// Stores the optional `LEETCODE_SESSION` cookie in the Keychain as an internet
/// password (§2: never in plaintext). The app works fully without it; it only
/// unlocks private-profile data and true solved-status filtering (§8.3).
public enum Keychain {
    public static let server = "leetcode.com"
    public static let account = "LEETCODE_SESSION"

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
        ]
    }

    @discardableResult
    public static func saveSessionCookie(_ value: String) -> Bool {
        delete()
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        var query = baseQuery()
        query[kSecValueData as String] = Data(trimmed.utf8)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    public static func sessionCookie() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public static func delete() -> Bool {
        SecItemDelete(baseQuery() as CFDictionary) == errSecSuccess
    }
}
