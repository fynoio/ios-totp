import XCTest
@testable import FynoTOTP

/// End-to-end tests through the public API, including the Keychain.
final class FynoTOTPTests: XCTestCase {

    private var directory: URL!
    private var sdk: FynoTOTP!
    private let config = TotpConfig(digits: 8, period: 30, algorithm: "SHA1")
    private let seed = "12345678901234567890"

    override func setUpWithError() throws {
        try skipUnlessKeychainAvailable()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sdk = FynoTOTP(keyStorage: KeyStorage(), databaseDirectory: directory, wipesOrphanedSecrets: false)
    }

    override func tearDownWithError() throws {
        guard let directory = directory else { return }
        try? KeyStorage().deleteSecret(tenantId: "t1")
        sdk.setClockOffset(0)
        try FileManager.default.removeItem(at: directory)
    }

    private func assertFails<T>(_ expected: FynoError, _ body: () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? FynoError, expected, file: file, line: line)
        }
    }

    func testGeneratesCodeMatchingGenerator() async throws {
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        try await sdk.setConfig(tenantId: "t1", config: config)

        let totp = try await sdk.getTotpCode(tenantId: "t1")
        let expected = try TOTPGenerator.generate(secret: Array(seed.utf8), time: Date().timeIntervalSince1970, config: config)
        XCTAssertEqual(totp.code, expected)
        XCTAssertTrue((1...30).contains(totp.remainingSeconds))
        XCTAssertEqual(totp.expiresAt.timeIntervalSinceNow, Double(totp.remainingSeconds), accuracy: 1.5)
    }

    func testClockOffsetIsApplied() async throws {
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        try await sdk.setConfig(tenantId: "t1", config: config)
        sdk.setClockOffset(59 - Date().timeIntervalSince1970)

        let totp = try await sdk.getTotpCode(tenantId: "t1")
        XCTAssertEqual(totp.code, "94287082") // RFC 6238 vector at T=59
    }

    func testGetTotpBeforeSetConfigFailsInsteadOfCrashing() async throws {
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        await assertFails(.configMissing) { try await self.sdk.getTotpCode(tenantId: "t1") }
    }

    func testReRegisterKeepsConfigAndUpdatesSecret() async throws {
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: "old-secret")
        try await sdk.setConfig(tenantId: "t1", config: config)
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        sdk.setClockOffset(59 - Date().timeIntervalSince1970)

        let code = try await sdk.getTotpCode(tenantId: "t1").code
        XCTAssertEqual(code, "94287082")
    }

    func testUnknownAndInactiveTenants() async throws {
        await assertFails(.tenantNotFound) { try await self.sdk.getTotpCode(tenantId: "nope") }

        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        try await sdk.setConfig(tenantId: "t1", config: config)
        try await sdk.setTenantActive(tenantId: "t1", isActive: false)
        await assertFails(.tenantInactive) { try await self.sdk.getTotpCode(tenantId: "t1") }
        let active = try await sdk.fetchActiveTenants()
        XCTAssertTrue(active.isEmpty)

        try await sdk.setTenantActive(tenantId: "t1", isActive: true)
        _ = try await sdk.getTotpCode(tenantId: "t1")
    }

    func testInputValidation() async {
        await assertFails(.invalidTenantId) { try await self.sdk.registerTenant(tenantId: " ", tenantLabel: "x", totpToken: self.seed) }
        await assertFails(.invalidSecret) { try await self.sdk.registerTenant(tenantId: "t1", tenantLabel: "x", totpToken: "") }
        await assertFails(.tenantNotFound) { try await self.sdk.setConfig(tenantId: "nope", config: self.config) }
        await assertFails(.invalidConfig(reason: "period must be greater than 0, got 0")) {
            try await self.sdk.setConfig(tenantId: "t1", config: TotpConfig(digits: 6, period: 0, algorithm: "SHA1"))
        }
    }

    func testDeleteTenantData() async throws {
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        try await sdk.setConfig(tenantId: "t1", config: config)

        let deleted = expectation(description: "deleted")
        sdk.deleteTenantData(tenantId: "t1") { result in
            if case .failure(let error) = result { XCTFail("delete failed: \(error)") }
            deleted.fulfill()
        }
        await fulfillment(of: [deleted], timeout: 5)

        await assertFails(.tenantNotFound) { try await self.sdk.getTotpCode(tenantId: "t1") }
        XCTAssertThrowsError(try KeyStorage().retrieveSecret(tenantId: "t1")) { error in
            XCTAssertEqual(error as? KeychainError, .itemNotFound)
        }
    }

    func testCallsRunInOrder() async throws {
        // Fire-and-forget delete must finish before the following fetch.
        try await sdk.registerTenant(tenantId: "t1", tenantLabel: "Tenant", totpToken: seed)
        sdk.deleteTenantData(tenantId: "t1")
        let tenants = try await sdk.fetchActiveTenants()
        XCTAssertTrue(tenants.isEmpty)
    }

    func testDeviceUuidIsStable() async throws {
        let first = try await sdk.getDeviceUuid()
        try await sdk.initFynoConfig(wsid: "ws", distinctId: "user")
        let second = try await sdk.getDeviceUuid()
        XCTAssertEqual(first, second)
    }
}
