import Foundation

/// async/await versions of the completion-handler API.
/// `deleteTenantData` has none: an async overload would make existing `deleteTenantData(tenantId:)`
/// calls inside async code fail to compile.
public extension FynoTOTP {

    func initFynoConfig(wsid: String, distinctId: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            initFynoConfig(wsid: wsid, distinctId: distinctId) { continuation.resume(with: $0) }
        }
    }

    func getDeviceUuid() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            getDeviceUuid { continuation.resume(with: $0) }
        }
    }

    func registerTenant(tenantId: String, tenantLabel: String, totpToken: String) async throws {
        try await withCheckedThrowingContinuation { continuation in
            registerTenant(tenantId: tenantId, tenantLabel: tenantLabel, totpToken: totpToken) { continuation.resume(with: $0) }
        }
    }

    func setConfig(tenantId: String, config: TotpConfig) async throws {
        try await withCheckedThrowingContinuation { continuation in
            setConfig(tenantId: tenantId, config: config) { continuation.resume(with: $0) }
        }
    }

    func setTenantActive(tenantId: String, isActive: Bool) async throws {
        try await withCheckedThrowingContinuation { continuation in
            setTenantActive(tenantId: tenantId, isActive: isActive) { continuation.resume(with: $0) }
        }
    }

    func fetchActiveTenants() async throws -> [ActiveTenant] {
        try await withCheckedThrowingContinuation { continuation in
            fetchActiveTenants { continuation.resume(with: $0) }
        }
    }

    func getTotpCode(tenantId: String) async throws -> TotpCode {
        try await withCheckedThrowingContinuation { continuation in
            getTotpCode(tenantId: tenantId) { continuation.resume(with: $0) }
        }
    }
}
