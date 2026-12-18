import Foundation
import CryptoKit

/// RFC 6238 TOTP generation. Pure and stateless so it can be tested against the RFC vectors.
enum TOTPGenerator {

    static let supportedDigits = 6...9
    static let supportedAlgorithms = ["SHA1", "SHA256", "SHA512"]

    /// Throws `FynoError.invalidConfig` if the config cannot produce a valid code.
    static func validate(_ config: TotpConfig) throws {
        guard supportedDigits.contains(config.digits) else {
            throw FynoError.invalidConfig(reason: "digits must be between \(supportedDigits.lowerBound) and \(supportedDigits.upperBound), got \(config.digits)")
        }
        guard config.period > 0 else {
            throw FynoError.invalidConfig(reason: "period must be greater than 0, got \(config.period)")
        }
        guard supportedAlgorithms.contains(config.algorithm.uppercased()) else {
            throw FynoError.unsupportedAlgorithm
        }
    }

    /// secret bytes, time in seconds since 1970, config with digits / algorithm ("SHA1", "SHA256", "SHA512") / period (seconds)
    static func generate(secret: [UInt8], time: TimeInterval, config: TotpConfig) throws -> String {
        try validate(config)
        guard time.isFinite, time >= 0 else { throw FynoError.invalidTime }

        let counter = UInt64(time) / UInt64(config.period)
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) } // 8 bytes BE
        let key = SymmetricKey(data: secret)

        let hash: [UInt8]
        switch config.algorithm.uppercased() {
        case "SHA1":
            hash = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case "SHA256":
            hash = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case "SHA512":
            hash = Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        default:
            throw FynoError.unsupportedAlgorithm
        }

        // dynamic truncation (RFC 4226 §5.3)
        guard let last = hash.last else { throw FynoError.hashingFailed }
        let offset = Int(last & 0x0f)
        guard offset + 4 <= hash.count else { throw FynoError.hashingFailed }
        let truncated = (UInt32(hash[offset]) & 0x7f) << 24
            | UInt32(hash[offset + 1]) << 16
            | UInt32(hash[offset + 2]) << 8
            | UInt32(hash[offset + 3])

        var mod: UInt32 = 1
        for _ in 0..<config.digits { mod *= 10 }
        let otp = String(truncated % mod)
        return String(repeating: "0", count: config.digits - otp.count) + otp
    }

    /// Seconds left before the code generated at `time` expires.
    static func remainingSeconds(time: TimeInterval, period: Int) -> Int {
        period - Int(UInt64(max(time, 0)) % UInt64(period))
    }
}
