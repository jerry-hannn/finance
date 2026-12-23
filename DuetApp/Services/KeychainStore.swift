import Foundation
#if canImport(Security)
import Security
#endif

/// Minimal Keychain wrapper for storing the household Cloudflare sync token securely on-device.
/// Works on free Apple Personal Teams without requiring paid capabilities.
enum KeychainStore {
    private static let service = "com.duetmoney.duet.sync"

    static func save(_ value: String, forKey account: String) {
        #if canImport(Security)
        guard let data = value.data(using: .utf8) else { return }
        delete(forKey: account)

        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: data,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
        #endif
    }

    static func load(forKey account: String) -> String? {
        #if canImport(Security)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    static func delete(forKey account: String) {
        #if canImport(Security)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}
