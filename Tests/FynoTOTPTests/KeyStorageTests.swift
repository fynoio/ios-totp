import XCTest
@testable import FynoTOTP

final class KeyStorageTests: XCTestCase {

    private let storage = KeyStorage()
    private let tenantId = "keystorage-test"

    override func setUpWithError() throws {
        try skipUnlessKeychainAvailable()
    }

    override func tearDown() {
        try? storage.deleteSecret(tenantId: tenantId)
    }

    /// Writes an item the way SDK 1.0.x did: no kSecAttrService.
    private func addLegacyItem(_ secret: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: KeyStorage.account(for: tenantId),
            kSecValueData as String: secret,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        XCTAssertEqual(SecItemAdd(query as CFDictionary, nil), errSecSuccess)
    }

    private func legacyItemCount() -> Int {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: KeyStorage.account(for: tenantId),
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: CFTypeRef?
        SecItemCopyMatching(query as CFDictionary, &result)
        let items = result as? [[String: Any]] ?? []
        return items.filter { ($0[kSecAttrService as String] as? String ?? "").isEmpty }.count
    }

    func testStoreOverwritesAndRetrieves() throws {
        try storage.storeSecret(tenantId: tenantId, secret: Data("one".utf8))
        try storage.storeSecret(tenantId: tenantId, secret: Data("two".utf8))
        XCTAssertEqual(try storage.retrieveSecret(tenantId: tenantId), Data("two".utf8))
    }

    func testDeleteMissingSecretSucceeds() {
        XCTAssertNoThrow(try storage.deleteSecret(tenantId: tenantId))
    }

    func testMigratesLegacyItemOnRead() throws {
        addLegacyItem(Data("legacy".utf8))
        XCTAssertEqual(try storage.retrieveSecret(tenantId: tenantId), Data("legacy".utf8))
        XCTAssertEqual(legacyItemCount(), 0)
        XCTAssertEqual(try storage.retrieveSecret(tenantId: tenantId), Data("legacy".utf8))
    }

    func testStoreRemovesLegacyItem() throws {
        addLegacyItem(Data("legacy".utf8))
        try storage.storeSecret(tenantId: tenantId, secret: Data("new".utf8))
        XCTAssertEqual(legacyItemCount(), 0)
        XCTAssertEqual(try storage.retrieveSecret(tenantId: tenantId), Data("new".utf8))
    }

    func testDeleteAllSecretsRemovesCurrentAndLegacyItems() throws {
        try storage.storeSecret(tenantId: "other-tenant", secret: Data("x".utf8))
        addLegacyItem(Data("legacy".utf8))
        storage.deleteAllSecrets()
        XCTAssertThrowsError(try storage.retrieveSecret(tenantId: "other-tenant"))
        XCTAssertThrowsError(try storage.retrieveSecret(tenantId: tenantId))
    }
}
