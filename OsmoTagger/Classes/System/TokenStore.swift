import Foundation
import Security

struct TokenStore {
    let service: String
    let defaults: UserDefaults

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read(_ account: String) throws -> String? {
        // Migrate on first use. Never erase the old value if Keychain is unavailable.
        if let legacy = defaults.string(forKey: account) {
            try write(legacy, for: account)
            return legacy
        }
        // A Keychain entry can outlive an installation. Require its local marker.
        guard defaults.bool(forKey: account + ".stored") else { return nil }
        var attributes = query(account)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(attributes as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = item as? Data,
              let value = String(data: bytes, encoding: .utf8) else {
            throw OSMError("Could not read the OpenStreetMap account from Keychain.")
        }
        return value
    }

    func write(_ token: String?, for account: String) throws {
        let attributes = query(account)
        if let token {
            let values: [String: Any] = [
                kSecValueData as String: Data(token.utf8),
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            var status = SecItemUpdate(attributes as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                let item = attributes.merging(values) { _, value in value }
                status = SecItemAdd(item as CFDictionary, nil)
            }
            guard status == errSecSuccess else {
                throw OSMError("Could not save the OpenStreetMap account to Keychain.")
            }
        } else {
            let status = SecItemDelete(attributes as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw OSMError("Could not remove the OpenStreetMap account from Keychain.")
            }
        }
        defaults.set(token != nil, forKey: account + ".stored")
        defaults.removeObject(forKey: account)
    }
}
