import Foundation
import Security

/// When the TOTP secrets can be read from the Keychain.
public enum KeychainAccessibility: Sendable {
    /// Only while the device is unlocked. Most secure; codes can't be generated on a locked device.
    case whenUnlockedThisDeviceOnly
    /// After the first unlock since boot. Needed to generate codes from extensions or while locked.
    case afterFirstUnlockThisDeviceOnly

    var secValue: CFString {
        switch self {
        case .whenUnlockedThisDeviceOnly: return kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlockThisDeviceOnly: return kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }
}

final class KeyStorage {
    static let service = "io.fyno.totp"
    static let accountPrefix = "fyno_totp_secret_"

    private let accessGroup: String?
    private let accessibility: KeychainAccessibility

    init(accessGroup: String? = nil, accessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly) {
        self.accessGroup = accessGroup
        self.accessibility = accessibility
    }

    static func account(for tenantId: String) -> String {
        return "\(accountPrefix)\(tenantId)"
    }

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
        if let accessGroup = accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    // MARK: - Public operations

    func storeSecret(tenantId: String, secret: Data) throws {
        let account = Self.account(for: tenantId)
        let query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: secret,
            kSecAttrAccessible as String: accessibility.secValue
        ]

        // Update in place so a failed write never loses the existing secret.
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let add = query.merging(attributes) { _, new in new }
            status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Self.error(for: status) }

        deleteLegacyItems(account: account)
    }

    func retrieveSecret(tenantId: String) throws -> Data {
        let account = Self.account(for: tenantId)
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return try migrateLegacyItem(tenantId: tenantId, account: account)
        }
        guard status == errSecSuccess else { throw Self.error(for: status) }
        guard let data = item as? Data else { throw KeychainError.unexpectedData }
        return data
    }

    func deleteSecret(tenantId: String) throws {
        let account = Self.account(for: tenantId)
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Self.error(for: status) }
        deleteLegacyItems(account: account)
    }

    /// Removes every secret this SDK has stored, including pre-1.1 items. Used when the app is
    /// freshly (re)installed, since Keychain items outlive the app's database.
    func deleteAllSecrets() {
        for item in sdkItems() {
            guard let ref = item[kSecValuePersistentRef as String] else { continue }
            deleteItem(persistentRef: ref)
        }
    }

    // MARK: - Legacy (pre-1.1) items, stored without kSecAttrService

    private func migrateLegacyItem(tenantId: String, account: String) throws -> Data {
        guard let legacy = legacyItems(account: account).first,
              let ref = legacy[kSecValuePersistentRef as String] else {
            throw KeychainError.itemNotFound
        }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecValuePersistentRef as String: ref,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { throw Self.error(for: status) }
        guard let data = item as? Data else { throw KeychainError.unexpectedData }

        // storeSecret writes the scoped item first, then removes the legacy one.
        try storeSecret(tenantId: tenantId, secret: data)
        return data
    }

    private func deleteLegacyItems(account: String) {
        for item in legacyItems(account: account) {
            guard let ref = item[kSecValuePersistentRef as String] else { continue }
            deleteItem(persistentRef: ref)
        }
    }

    private func legacyItems(account: String) -> [[String: Any]] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecReturnPersistentRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        return copyItems(query).filter { ($0[kSecAttrService as String] as? String ?? "").isEmpty }
    }

    /// Current and legacy items written by this SDK.
    private func sdkItems() -> [[String: Any]] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecReturnAttributes as String: true,
            kSecReturnPersistentRef as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        return copyItems(query).filter { item in
            let service = item[kSecAttrService as String] as? String ?? ""
            let account = item[kSecAttrAccount as String] as? String ?? ""
            return account.hasPrefix(Self.accountPrefix) && (service == Self.service || service.isEmpty)
        }
    }

    // MARK: - Helpers

    private func copyItems(_ query: [String: Any]) -> [[String: Any]] {
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return [] }
        return result as? [[String: Any]] ?? []
    }

    private func deleteItem(persistentRef: Any) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecValuePersistentRef as String: persistentRef
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func error(for status: OSStatus) -> KeychainError {
        switch status {
        case errSecItemNotFound: return .itemNotFound
        case errSecInteractionNotAllowed: return .deviceLocked
        default: return .unhandledError(status: status)
        }
    }
}
