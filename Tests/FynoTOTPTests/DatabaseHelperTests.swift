import XCTest
@testable import FynoTOTP

final class DatabaseHelperTests: XCTestCase {

    private var directory: URL!
    private var db: DatabaseHelper!
    private let config = TotpConfig(digits: 6, period: 30, algorithm: "SHA1")

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        db = try DatabaseHelper(directory: directory)
    }

    override func tearDownWithError() throws {
        db = nil
        try FileManager.default.removeItem(at: directory)
    }

    private func configJson() throws -> String {
        String(data: try JSONEncoder().encode(config), encoding: .utf8)!
    }

    func testDetectsNewDatabase() throws {
        XCTAssertTrue(db.isNewDatabase)
        XCTAssertFalse(try DatabaseHelper(directory: directory).isNewDatabase)
    }

    func testReRegisteringKeepsConfig() throws {
        try db.registerTenant(tenantId: "t1", tenantLabel: "Old", status: 1)
        try db.setConfig(tenantId: "t1", configJson: try configJson())
        try db.registerTenant(tenantId: "t1", tenantLabel: "New", status: 1)

        XCTAssertEqual(try db.getTotpData(tenantId: "t1")?.config, config)
        XCTAssertEqual(try db.getActiveTenants(status: 1), [ActiveTenant(tenantId: "t1", tenantLabel: "New", config: config)])
    }

    func testMissingConfigIsNilNotACrash() throws {
        try db.registerTenant(tenantId: "t1", tenantLabel: "A", status: 1)
        let data = try XCTUnwrap(try db.getTotpData(tenantId: "t1"))
        XCTAssertNil(data.config)
    }

    func testCorruptConfigThrows() throws {
        try db.registerTenant(tenantId: "t1", tenantLabel: "A", status: 1)
        try db.setConfig(tenantId: "t1", configJson: "{}")
        XCTAssertThrowsError(try db.getTotpData(tenantId: "t1")) { error in
            guard case FynoError.invalidConfig = error else { return XCTFail("got \(error)") }
        }
    }

    func testSetConfigOnUnknownTenantThrows() {
        XCTAssertThrowsError(try db.setConfig(tenantId: "missing", configJson: "{}")) { error in
            XCTAssertEqual(error as? FynoError, .tenantNotFound)
        }
    }

    func testSetStatus() throws {
        try db.registerTenant(tenantId: "t1", tenantLabel: "A", status: 1)
        try db.setStatus(tenantId: "t1", status: 0)
        XCTAssertEqual(try db.getTotpData(tenantId: "t1")?.status, 0)
        XCTAssertEqual(try db.getActiveTenants(status: 1), [])
        XCTAssertThrowsError(try db.setStatus(tenantId: "missing", status: 0))
    }

    func testDeleteTenant() throws {
        try db.registerTenant(tenantId: "t1", tenantLabel: "A", status: 1)
        try db.deleteTenant(tenantId: "t1")
        XCTAssertNil(try db.getTotpData(tenantId: "t1"))
        XCTAssertFalse(try db.tenantExists(tenantId: "t1"))
    }

    func testActiveTenantsKeepRegistrationOrder() throws {
        for id in ["c", "a", "b"] {
            try db.registerTenant(tenantId: id, tenantLabel: id, status: 1)
        }
        try db.registerTenant(tenantId: "c", tenantLabel: "c2", status: 1)
        XCTAssertEqual(try db.getActiveTenants(status: 1).map(\.tenantId), ["c", "a", "b"])
    }

    func testDeviceUuidIsStableAcrossInitFynoConfig() throws {
        let uuid = try db.getOrCreateDeviceUuid()
        try db.initFynoConfig(wsid: "ws", distinctId: "user")
        try db.initFynoConfig(wsid: "ws2", distinctId: "user2")
        XCTAssertEqual(try db.getOrCreateDeviceUuid(), uuid)
    }

    func testInitFynoConfigCreatesDeviceUuid() throws {
        try db.initFynoConfig(wsid: "ws", distinctId: "user")
        let uuid = try db.getOrCreateDeviceUuid()
        XCTAssertNotNil(UUID(uuidString: uuid))
    }
}
