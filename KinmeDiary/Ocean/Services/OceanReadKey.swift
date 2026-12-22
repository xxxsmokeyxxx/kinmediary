import Foundation
import Security

// Only the read key is accepted in the UI; never embed the upload key or Copernicus password.
enum OceanReadKey {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "jp.kinmediary.forecast",
            kSecAttrAccount as String: "heteml-read-key"
        ]
    }

    static func load() throws -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw OceanForecastError.keychain(status) }
        guard let data = result as? Data, let text = String(data: data, encoding: .utf8) else {
            throw OceanForecastError.invalidKey
        }
        return text
    }
    static func save(_ input: String) throws {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.count == 64, key.allSatisfy({ "0123456789abcdef".contains($0) })
        else { throw OceanForecastError.invalidKey }
        let attrs: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = query
            attrs.forEach { newItem[$0.key] = $0.value }
            let added = SecItemAdd(newItem as CFDictionary, nil)
            guard added == errSecSuccess else { throw OceanForecastError.keychain(added) }
        } else if status != errSecSuccess {
            throw OceanForecastError.keychain(status)
        }
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw OceanForecastError.keychain(status)
        }
    }
}
