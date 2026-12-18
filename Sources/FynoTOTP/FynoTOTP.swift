import Foundation

/// Entry point of the SDK. Every completion handler is called on the main queue.
///
/// Instances are lightweight: all of them share one database connection and one serial work
/// queue, so calls run in the order they're made, even across instances.
public class FynoTOTP {
    private static let STATUS_ACTIVE = 1
    private static let STATUS_INACTIVE = 0

    private static let workQueue = DispatchQueue(label: "io.fyno.totp", qos: .userInitiated)
    // Only touched on workQueue.
    private static var databases: [String: DatabaseHelper] = [:]
    private static var clockOffset: TimeInterval = 0

    private let keyStorage: KeyStorage
    private let databaseDirectory: URL?
    private let wipesOrphanedSecrets: Bool

    /// - Parameters:
    ///   - keychainAccessGroup: shared Keychain access group, needed to generate codes from an app
    ///     extension. When set, the SDK no longer clears leftover secrets after a reinstall,
    ///     because other apps or extensions in the group may still be using them.
    ///   - keychainAccessibility: when secrets can be read. Use `.afterFirstUnlockThisDeviceOnly`
    ///     to generate codes while the device is locked.
    public convenience init(keychainAccessGroup: String? = nil,
                            keychainAccessibility: KeychainAccessibility = .whenUnlockedThisDeviceOnly) {
        self.init(keyStorage: KeyStorage(accessGroup: keychainAccessGroup, accessibility: keychainAccessibility),
                  databaseDirectory: nil,
                  wipesOrphanedSecrets: keychainAccessGroup == nil)
    }

    init(keyStorage: KeyStorage, databaseDirectory: URL?, wipesOrphanedSecrets: Bool) {
        self.keyStorage = keyStorage
        self.databaseDirectory = databaseDirectory
        self.wipesOrphanedSecrets = wipesOrphanedSecrets
    }

    // MARK: - Init Fyno config

    public func initFynoConfig(wsid: String, distinctId: String, completion: @escaping (Result<Void, Error>) -> Void) {
        run(completion) {
            try self.database().initFynoConfig(wsid: wsid, distinctId: distinctId)
        }
    }

    /// The UUID identifying this app install, as sent in `CompletionRequest.deviceUuid`.
    public func getDeviceUuid(completion: @escaping (Result<String, Error>) -> Void) {
        run(completion) {
            try self.database().getOrCreateDeviceUuid()
        }
    }

    // MARK: - Tenant register & config

    public func registerTenant(tenantId: String, tenantLabel: String, totpToken: String, completion: @escaping (Result<Void, Error>) -> Void) {
        run(completion) {
            try Self.validate(tenantId: tenantId)
            guard !totpToken.isEmpty, let secret = totpToken.data(using: .utf8) else { throw FynoError.invalidSecret }

            let db = try self.database()
            let previousSecret = try db.tenantExists(tenantId: tenantId)
                ? try? self.keyStorage.retrieveSecret(tenantId: tenantId)
                : nil

            try self.keyStorage.storeSecret(tenantId: tenantId, secret: secret)
            do {
                try db.registerTenant(tenantId: tenantId, tenantLabel: tenantLabel, status: Self.STATUS_ACTIVE)
            } catch {
                // Put the Keychain back the way it was so it stays in sync with the database.
                if let previousSecret = previousSecret {
                    try? self.keyStorage.storeSecret(tenantId: tenantId, secret: previousSecret)
                } else {
                    try? self.keyStorage.deleteSecret(tenantId: tenantId)
                }
                throw error
            }
        }
    }

    public func setConfig(tenantId: String, config: TotpConfig, completion: @escaping (Result<Void, Error>) -> Void) {
        run(completion) {
            try Self.validate(tenantId: tenantId)
            try TOTPGenerator.validate(config)
            let data = try JSONEncoder().encode(config)
            guard let json = String(data: data, encoding: .utf8) else {
                throw FynoError.invalidConfig(reason: "config could not be encoded")
            }
            try self.database().setConfig(tenantId: tenantId, configJson: json)
        }
    }

    /// Activates or deactivates a tenant without deleting its secret.
    /// Inactive tenants are excluded from `fetchActiveTenants` and `getTotp` fails with `FynoError.tenantInactive`.
    public func setTenantActive(tenantId: String, isActive: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        run(completion) {
            try Self.validate(tenantId: tenantId)
            try self.database().setStatus(tenantId: tenantId, status: isActive ? Self.STATUS_ACTIVE : Self.STATUS_INACTIVE)
        }
    }

    /// Deletes the tenant's database rows and Keychain secret. Deleting an unknown tenant succeeds.
    public func deleteTenantData(tenantId: String, completion: ((Result<Void, Error>) -> Void)? = nil) {
        run(completion ?? { _ in }) {
            try Self.validate(tenantId: tenantId)
            try self.database().deleteTenant(tenantId: tenantId)
            try self.keyStorage.deleteSecret(tenantId: tenantId)
        }
    }

    // MARK: - Fetch Active Tenants

    public func fetchActiveTenants(completion: @escaping (Result<[ActiveTenant], Error>) -> Void) {
        run(completion) {
            try self.database().getActiveTenants(status: Self.STATUS_ACTIVE)
        }
    }

    // MARK: - Get TOTP

    /// The current code for the tenant. Fails with `FynoError.tenantNotFound`,
    /// `.tenantInactive` or `.configMissing` instead of returning nil.
    public func getTotp(tenantId: String, completion: @escaping (Result<String?, Error>) -> Void) {
        getTotpCode(tenantId: tenantId) { result in
            completion(result.map { $0.code })
        }
    }

    /// The current code for the tenant, with its remaining validity for countdown UIs.
    public func getTotpCode(tenantId: String, completion: @escaping (Result<TotpCode, Error>) -> Void) {
        run(completion) {
            try Self.validate(tenantId: tenantId)
            guard let totpData = try self.database().getTotpData(tenantId: tenantId) else {
                throw FynoError.tenantNotFound
            }
            guard totpData.status == Self.STATUS_ACTIVE else { throw FynoError.tenantInactive }
            guard let config = totpData.config else { throw FynoError.configMissing }

            let secretData = try self.keyStorage.retrieveSecret(tenantId: tenantId)
            guard let secretString = String(data: secretData, encoding: .utf8) else {
                throw FynoError.invalidSecretEncoding
            }

            let offset = Self.clockOffset
            let now = Date().timeIntervalSince1970 + offset
            let code = try TOTPGenerator.generate(secret: Array(secretString.utf8), time: now, config: config)
            let remaining = TOTPGenerator.remainingSeconds(time: now, period: config.period)
            let expiresAt = Date(timeIntervalSince1970: now.rounded(.down) + Double(remaining) - offset)
            return TotpCode(code: code, period: config.period, remainingSeconds: remaining, expiresAt: expiresAt)
        }
    }

    // MARK: - Clock

    /// Corrects for a wrong device clock: pass `serverTime - deviceTime` in seconds, or 0 to reset.
    /// Applies to all instances.
    public func setClockOffset(_ seconds: TimeInterval) {
        Self.workQueue.async {
            Self.clockOffset = seconds.isFinite ? seconds : 0
        }
    }

    // MARK: - Helpers

    /// Must be called on workQueue.
    private func database() throws -> DatabaseHelper {
        let key = databaseDirectory?.path ?? ""
        if let db = Self.databases[key] { return db }

        let db = try DatabaseHelper(directory: databaseDirectory)
        if db.isNewDatabase && wipesOrphanedSecrets {
            // Fresh install or reinstall: Keychain items survive app deletion, the database doesn't.
            keyStorage.deleteAllSecrets()
        }
        Self.databases[key] = db
        return db
    }

    private static func validate(tenantId: String) throws {
        guard !tenantId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FynoError.invalidTenantId
        }
    }

    private func run<T>(_ completion: @escaping (Result<T, Error>) -> Void, _ work: @escaping () throws -> T) {
        Self.workQueue.async {
            let result = Result { try work() }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
