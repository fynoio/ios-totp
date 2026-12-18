import Foundation

public enum FynoError: Error, Equatable {
    case invalidSecret
    case invalidSecretEncoding
    case unsupportedAlgorithm
    case hashingFailed
    case invalidTenantId
    case invalidConfig(reason: String)
    case invalidTime
    case tenantNotFound
    case tenantInactive
    case configMissing
    case databaseUnavailable(reason: String)
    case databaseError(reason: String)
}

extension FynoError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidSecret: return "The TOTP secret is empty or invalid."
        case .invalidSecretEncoding: return "The stored TOTP secret is not valid UTF-8."
        case .unsupportedAlgorithm: return "Unsupported TOTP algorithm. Use SHA1, SHA256 or SHA512."
        case .hashingFailed: return "Failed to compute the TOTP hash."
        case .invalidTenantId: return "The tenant ID is empty."
        case .invalidConfig(let reason): return "Invalid TOTP config: \(reason)."
        case .invalidTime: return "The device clock returned an invalid time."
        case .tenantNotFound: return "No tenant is registered with this ID."
        case .tenantInactive: return "The tenant is not active."
        case .configMissing: return "No TOTP config has been set for this tenant. Call setConfig first."
        case .databaseUnavailable(let reason): return "The FynoTOTP database could not be opened: \(reason)."
        case .databaseError(let reason): return "FynoTOTP database error: \(reason)."
        }
    }
}

public enum KeychainError: Error, Equatable {
    case itemNotFound
    case unexpectedData
    /// The item is protected and the device is locked (errSecInteractionNotAllowed).
    case deviceLocked
    case unhandledError(status: OSStatus)
}

extension KeychainError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .itemNotFound: return "The TOTP secret was not found in the Keychain."
        case .unexpectedData: return "The Keychain returned unexpected data."
        case .deviceLocked: return "The TOTP secret cannot be read while the device is locked."
        case .unhandledError(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "unknown error"
            return "Keychain error \(status): \(message)."
        }
    }
}
