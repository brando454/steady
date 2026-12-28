import Foundation
import Security

protocol TokenStoring: AnyObject {
    func read() -> String?
    func write(_ token: String)
    func clear()
}

/// The bearer token lasts until logout or until an admin removes the account.
final class KeychainStore: TokenStoring {
    private let service = "com.brando454.steady.nutrition"
    private let account = "session"

    func read() -> String? {
        var query = base()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ token: String) {
        clear()
        var query = base()
        query[kSecValueData as String] = Data(token.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }

    func clear() {
        SecItemDelete(base() as CFDictionary)
    }

    private func base() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

final class MemoryTokenStore: TokenStoring {
    var token: String?
    func read() -> String? { token }
    func write(_ token: String) { self.token = token }
    func clear() { token = nil }
}
