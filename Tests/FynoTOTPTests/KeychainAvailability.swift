import XCTest

/// SPM test bundles run without a host app on the iOS Simulator, and the Keychain rejects them with
/// errSecMissingEntitlement. Keychain tests skip in that case; run them from a hosted test target.
func skipUnlessKeychainAvailable() throws {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.fyno.totp.tests",
        kSecAttrAccount as String: "probe",
        kSecValueData as String: Data()
    ]
    SecItemDelete(query as CFDictionary)
    let status = SecItemAdd(query as CFDictionary, nil)
    SecItemDelete(query as CFDictionary)
    if status == errSecMissingEntitlement {
        throw XCTSkip("Keychain unavailable without a host app (errSecMissingEntitlement)")
    }
}
