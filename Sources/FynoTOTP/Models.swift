import Foundation

public struct CompletionRequest: Codable, Equatable, Sendable {
    enum CodingKeys: String, CodingKey {
        case tenantId = "tenant_id"
        case enrolmentId = "enrolment_id"
        case otp
        case deviceUuid = "device_uuid"
        case userId = "user_id"
    }
    public let tenantId: String
    public let enrolmentId: String
    public let otp: String
    public let deviceUuid: String
    public let userId: String

    public init(tenantId: String, enrolmentId: String, otp: String, deviceUuid: String, userId: String) {
        self.tenantId = tenantId
        self.enrolmentId = enrolmentId
        self.otp = otp
        self.deviceUuid = deviceUuid
        self.userId = userId
    }
}

public struct RegistrationRequest: Codable, Equatable, Sendable {
    enum CodingKeys: String, CodingKey {
        case tenantId = "tenant_id"
        case userId = "user_id"
    }
    public let tenantId: String
    public let userId: String

    public init(tenantId: String, userId: String) {
        self.tenantId = tenantId
        self.userId = userId
    }
}

public struct ErrorResponse: Codable, Equatable, Sendable {
    public let error: String
    public let message: String

    public init(error: String, message: String) {
        self.error = error
        self.message = message
    }
}

public struct SuccessResponse: Codable, Equatable, Sendable {
    enum CodingKeys: String, CodingKey {
        case enrolmentId = "enrolment_id"
        case config
    }
    public let enrolmentId: String
    public let config: TotpConfig

    public init(enrolmentId: String, config: TotpConfig) {
        self.enrolmentId = enrolmentId
        self.config = config
    }
}

public struct TotpConfig: Codable, Hashable, Sendable {
    public let digits: Int
    public let period: Int
    public let algorithm: String

    public init(digits: Int, period: Int, algorithm: String) {
        self.digits = digits
        self.period = period
        self.algorithm = algorithm
    }
}

/// A generated code and how long it stays valid.
public struct TotpCode: Hashable, Sendable {
    public let code: String
    /// The period the code was generated with, in seconds.
    public let period: Int
    /// Seconds until the code expires (1...period).
    public let remainingSeconds: Int
    /// When the code expires, in device time.
    public let expiresAt: Date

    public init(code: String, period: Int, remainingSeconds: Int, expiresAt: Date) {
        self.code = code
        self.period = period
        self.remainingSeconds = remainingSeconds
        self.expiresAt = expiresAt
    }
}

public struct ActiveTenant: Hashable, Identifiable, Sendable {
    public var id: String { tenantId }
    public let tenantId: String
    public let tenantLabel: String
    public let config: TotpConfig?

    public init(tenantId: String, tenantLabel: String, config: TotpConfig?) {
        self.tenantId = tenantId
        self.tenantLabel = tenantLabel
        self.config = config
    }
}

struct TotpData {
    let config: TotpConfig?
    let status: Int
}
