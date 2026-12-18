import Foundation
import FMDB

final class DatabaseHelper {

    static let filename = "FynoTotp.sqlite"

    private let dbQueue: FMDatabaseQueue

    /// True when no database existed before this instance created one, i.e. a fresh install or
    /// reinstall. Anything left in the Keychain at that point belongs to a previous install.
    let isNewDatabase: Bool

    // Table names
    private let TABLE_FYNO_CONFIG = "fyno_config"
    private let TABLE_TENANTS = "tenants_config"
    private let TABLE_TENANT_KEYS = "tenant_keys"

    // Columns
    private let COLUMN_CONFIG_ID = "id"
    private let COLUMN_WSID = "wsid"
    private let COLUMN_DISTINCT_ID = "distinct_id"
    private let COLUMN_DEVICE_UUID = "device_uuid"

    private let COLUMN_TENANT_ID = "tenant_id"
    private let COLUMN_TENANT_LABEL = "tenant_label"
    private let COLUMN_CONFIG_JSON = "config_json"

    private let COLUMN_SECRET_ALIAS = "encrypted_secret_alias"
    private let COLUMN_IV = "iv" // unused, kept so older SDK versions can still read the table
    private let COLUMN_STATUS = "status"

    // MARK: - Init

    /// - Parameter directory: where to keep the database. Defaults to `Application Support/FynoTOTP`.
    init(directory: URL? = nil) throws {
        let fm = FileManager.default
        let dir = try directory ?? Self.defaultDirectory()
        var fileURL = dir.appendingPathComponent(Self.filename)

        var isNew = !fm.fileExists(atPath: fileURL.path)
        if isNew, directory == nil, let legacyURL = Self.legacyDatabaseURL(), fm.fileExists(atPath: legacyURL.path) {
            isNew = false
            if !Self.moveDatabase(from: legacyURL, to: fileURL) {
                // Keep using the old location rather than lose the user's tenants.
                fileURL = legacyURL
            }
        }
        isNewDatabase = isNew

        guard let queue = FMDatabaseQueue(url: fileURL) else {
            throw FynoError.databaseUnavailable(reason: "could not open \(fileURL.lastPathComponent)")
        }
        dbQueue = queue
        try createTables()
    }

    private static func defaultDirectory() throws -> URL {
        let fm = FileManager.default
        do {
            var dir = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("FynoTOTP", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            // Keychain secrets are ThisDeviceOnly and never restored, so a restored database would
            // reference secrets that don't exist.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try dir.setResourceValues(values)
            return dir
        } catch {
            throw FynoError.databaseUnavailable(reason: error.localizedDescription)
        }
    }

    /// SDK versions before 1.1 stored the database in Documents.
    private static func legacyDatabaseURL() -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(filename)
    }

    private static func moveDatabase(from source: URL, to destination: URL) -> Bool {
        let fm = FileManager.default
        do {
            try fm.moveItem(at: source, to: destination)
        } catch {
            return false
        }
        for suffix in ["-journal", "-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: source.path + suffix)
            if fm.fileExists(atPath: sidecar.path) {
                try? fm.moveItem(at: sidecar, to: URL(fileURLWithPath: destination.path + suffix))
            }
        }
        return true
    }

    // MARK: - Create Tables

    private func createTables() throws {
        try write { db in
            try db.executeUpdate("""
                CREATE TABLE IF NOT EXISTS \(TABLE_FYNO_CONFIG) (
                    \(COLUMN_CONFIG_ID) INTEGER PRIMARY KEY,
                    \(COLUMN_WSID) TEXT,
                    \(COLUMN_DISTINCT_ID) TEXT,
                    \(COLUMN_DEVICE_UUID) TEXT
                );
            """, values: nil)

            try db.executeUpdate("""
                CREATE TABLE IF NOT EXISTS \(TABLE_TENANTS) (
                    \(COLUMN_TENANT_ID) TEXT PRIMARY KEY,
                    \(COLUMN_TENANT_LABEL) TEXT,
                    \(COLUMN_CONFIG_JSON) TEXT
                );
            """, values: nil)

            try db.executeUpdate("""
                CREATE TABLE IF NOT EXISTS \(TABLE_TENANT_KEYS) (
                    \(COLUMN_TENANT_ID) TEXT PRIMARY KEY,
                    \(COLUMN_SECRET_ALIAS) TEXT,
                    \(COLUMN_IV) TEXT,
                    \(COLUMN_STATUS) INTEGER,
                    FOREIGN KEY(\(COLUMN_TENANT_ID)) REFERENCES \(TABLE_TENANTS)(\(COLUMN_TENANT_ID))
                );
            """, values: nil)
        }
    }

    // MARK: - Fyno config

    func initFynoConfig(wsid: String, distinctId: String) throws {
        try write { db in
            // Keep the existing device UUID; only generate one the first time.
            try db.executeUpdate("""
                INSERT INTO \(TABLE_FYNO_CONFIG)
                (\(COLUMN_CONFIG_ID), \(COLUMN_WSID), \(COLUMN_DISTINCT_ID), \(COLUMN_DEVICE_UUID))
                VALUES (1, ?, ?, ?)
                ON CONFLICT(\(COLUMN_CONFIG_ID)) DO UPDATE SET
                    \(COLUMN_WSID) = excluded.\(COLUMN_WSID),
                    \(COLUMN_DISTINCT_ID) = excluded.\(COLUMN_DISTINCT_ID),
                    \(COLUMN_DEVICE_UUID) = COALESCE(\(TABLE_FYNO_CONFIG).\(COLUMN_DEVICE_UUID), excluded.\(COLUMN_DEVICE_UUID))
            """, values: [wsid, distinctId, UUID().uuidString])
        }
    }

    /// Returns the persisted device UUID, creating and storing one if needed.
    func getOrCreateDeviceUuid() throws -> String {
        try write { db in
            try db.executeUpdate("""
                INSERT INTO \(TABLE_FYNO_CONFIG) (\(COLUMN_CONFIG_ID), \(COLUMN_DEVICE_UUID))
                VALUES (1, ?)
                ON CONFLICT(\(COLUMN_CONFIG_ID)) DO UPDATE SET
                    \(COLUMN_DEVICE_UUID) = COALESCE(\(TABLE_FYNO_CONFIG).\(COLUMN_DEVICE_UUID), excluded.\(COLUMN_DEVICE_UUID))
            """, values: [UUID().uuidString])

            let rs = try db.executeQuery("""
                SELECT \(COLUMN_DEVICE_UUID) FROM \(TABLE_FYNO_CONFIG) WHERE \(COLUMN_CONFIG_ID) = 1
            """, values: nil)
            defer { rs.close() }
            guard rs.next(), let uuid = rs.string(forColumn: COLUMN_DEVICE_UUID) else {
                throw FynoError.databaseError(reason: "device UUID could not be stored")
            }
            return uuid
        }
    }

    // MARK: - Tenants

    func tenantExists(tenantId: String) throws -> Bool {
        try read { db in
            let rs = try db.executeQuery("""
                SELECT 1 FROM \(TABLE_TENANTS) WHERE \(COLUMN_TENANT_ID) = ?
            """, values: [tenantId])
            defer { rs.close() }
            return rs.next()
        }
    }

    /// Inserts or updates the tenant and its key row in one transaction. An existing config is kept.
    func registerTenant(tenantId: String, tenantLabel: String, status: Int) throws {
        try write { db in
            try db.executeUpdate("""
                INSERT INTO \(TABLE_TENANTS) (\(COLUMN_TENANT_ID), \(COLUMN_TENANT_LABEL))
                VALUES (?, ?)
                ON CONFLICT(\(COLUMN_TENANT_ID)) DO UPDATE SET
                    \(COLUMN_TENANT_LABEL) = excluded.\(COLUMN_TENANT_LABEL)
            """, values: [tenantId, tenantLabel])

            // The alias column is no longer read; it's still written for older SDK versions.
            try db.executeUpdate("""
                INSERT INTO \(TABLE_TENANT_KEYS)
                (\(COLUMN_TENANT_ID), \(COLUMN_SECRET_ALIAS), \(COLUMN_IV), \(COLUMN_STATUS))
                VALUES (?, ?, NULL, ?)
                ON CONFLICT(\(COLUMN_TENANT_ID)) DO UPDATE SET
                    \(COLUMN_SECRET_ALIAS) = excluded.\(COLUMN_SECRET_ALIAS),
                    \(COLUMN_STATUS) = excluded.\(COLUMN_STATUS)
            """, values: [tenantId, KeyStorage.account(for: tenantId), status])
        }
    }

    func setConfig(tenantId: String, configJson: String) throws {
        try write { db in
            try db.executeUpdate("""
                UPDATE \(TABLE_TENANTS)
                SET \(COLUMN_CONFIG_JSON) = ?
                WHERE \(COLUMN_TENANT_ID) = ?
            """, values: [configJson, tenantId])
            guard db.changes > 0 else { throw FynoError.tenantNotFound }
        }
    }

    func setStatus(tenantId: String, status: Int) throws {
        try write { db in
            try db.executeUpdate("""
                UPDATE \(TABLE_TENANT_KEYS)
                SET \(COLUMN_STATUS) = ?
                WHERE \(COLUMN_TENANT_ID) = ?
            """, values: [status, tenantId])
            guard db.changes > 0 else { throw FynoError.tenantNotFound }
        }
    }

    func deleteTenant(tenantId: String) throws {
        try write { db in
            try db.executeUpdate("DELETE FROM \(TABLE_TENANT_KEYS) WHERE \(COLUMN_TENANT_ID) = ?", values: [tenantId])
            try db.executeUpdate("DELETE FROM \(TABLE_TENANTS) WHERE \(COLUMN_TENANT_ID) = ?", values: [tenantId])
        }
    }

    func getTotpData(tenantId: String) throws -> TotpData? {
        try read { db in
            let rs = try db.executeQuery("""
                SELECT t.\(COLUMN_CONFIG_JSON), k.\(COLUMN_STATUS)
                FROM \(TABLE_TENANTS) t
                JOIN \(TABLE_TENANT_KEYS) k ON t.\(COLUMN_TENANT_ID) = k.\(COLUMN_TENANT_ID)
                WHERE t.\(COLUMN_TENANT_ID) = ?
            """, values: [tenantId])
            defer { rs.close() }

            guard rs.next() else { return nil }
            let config = try rs.string(forColumn: COLUMN_CONFIG_JSON).map { json -> TotpConfig in
                guard let config = Self.decodeConfig(json) else {
                    throw FynoError.invalidConfig(reason: "stored config could not be read")
                }
                return config
            }
            return TotpData(config: config, status: Int(rs.int(forColumn: COLUMN_STATUS)))
        }
    }

    func getActiveTenants(status: Int) throws -> [ActiveTenant] {
        try read { db in
            let rs = try db.executeQuery("""
                SELECT t.\(COLUMN_TENANT_ID),
                       t.\(COLUMN_TENANT_LABEL),
                       t.\(COLUMN_CONFIG_JSON)
                FROM \(TABLE_TENANTS) t
                JOIN \(TABLE_TENANT_KEYS) k
                ON t.\(COLUMN_TENANT_ID) = k.\(COLUMN_TENANT_ID)
                WHERE k.\(COLUMN_STATUS) = ?
                ORDER BY t.rowid
            """, values: [status])
            defer { rs.close() }

            var tenants: [ActiveTenant] = []
            while rs.next() {
                guard let tenantId = rs.string(forColumn: COLUMN_TENANT_ID) else { continue }
                tenants.append(
                    ActiveTenant(
                        tenantId: tenantId,
                        tenantLabel: rs.string(forColumn: COLUMN_TENANT_LABEL) ?? "",
                        config: rs.string(forColumn: COLUMN_CONFIG_JSON).flatMap(Self.decodeConfig)
                    )
                )
            }
            return tenants
        }
    }

    // MARK: - Helpers

    private static func decodeConfig(_ json: String) -> TotpConfig? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(TotpConfig.self, from: data)
    }

    private func read<T>(_ block: (FMDatabase) throws -> T) throws -> T {
        var result: Result<T, Error>!
        dbQueue.inDatabase { db in
            result = Result { try block(db) }
        }
        return try Self.mapError(result)
    }

    private func write<T>(_ block: (FMDatabase) throws -> T) throws -> T {
        var result: Result<T, Error>!
        dbQueue.inTransaction { db, rollback in
            result = Result { try block(db) }
            if case .failure = result { rollback.pointee = true }
        }
        return try Self.mapError(result)
    }

    private static func mapError<T>(_ result: Result<T, Error>) throws -> T {
        do {
            return try result.get()
        } catch let error as FynoError {
            throw error
        } catch {
            throw FynoError.databaseError(reason: error.localizedDescription)
        }
    }
}
