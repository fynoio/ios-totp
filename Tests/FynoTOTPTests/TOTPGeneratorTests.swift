import XCTest
@testable import FynoTOTP

final class TOTPGeneratorTests: XCTestCase {

    // RFC 6238 Appendix B. The seeds are ASCII, which is how the SDK turns the token into key bytes.
    private let sha1Seed = "12345678901234567890"
    private let sha256Seed = "12345678901234567890123456789012"
    private let sha512Seed = "1234567890123456789012345678901234567890123456789012345678901234"

    private let vectors: [(time: TimeInterval, sha1: String, sha256: String, sha512: String)] = [
        (59, "94287082", "46119246", "90693936"),
        (1111111109, "07081804", "68084774", "25091201"),
        (1111111111, "14050471", "67062674", "99943326"),
        (1234567890, "89005924", "91819424", "93441116"),
        (2000000000, "69279037", "90698825", "38618901"),
        (20000000000, "65353130", "77737706", "47863826"),
    ]

    private func code(_ seed: String, _ time: TimeInterval, _ algorithm: String, digits: Int = 8, period: Int = 30) throws -> String {
        try TOTPGenerator.generate(secret: Array(seed.utf8), time: time,
                                   config: TotpConfig(digits: digits, period: period, algorithm: algorithm))
    }

    func testRFC6238Vectors() throws {
        for v in vectors {
            XCTAssertEqual(try code(sha1Seed, v.time, "SHA1"), v.sha1, "SHA1 at \(v.time)")
            XCTAssertEqual(try code(sha256Seed, v.time, "SHA256"), v.sha256, "SHA256 at \(v.time)")
            XCTAssertEqual(try code(sha512Seed, v.time, "SHA512"), v.sha512, "SHA512 at \(v.time)")
        }
    }

    func testSixDigitsIsSuffixOfEightDigitCode() throws {
        XCTAssertEqual(try code(sha1Seed, 1111111109, "SHA1", digits: 6), "081804")
        XCTAssertEqual(try code(sha1Seed, 59, "SHA1", digits: 6), "287082")
    }

    func testNineDigits() throws {
        XCTAssertEqual(try code(sha1Seed, 59, "SHA1", digits: 9), "094287082")
        XCTAssertEqual(try code(sha1Seed, 1111111109, "SHA1", digits: 9), "907081804")
    }

    func testAlgorithmIsCaseInsensitive() throws {
        XCTAssertEqual(try code(sha256Seed, 59, "sha256"), "46119246")
    }

    func testRejectsInvalidDigits() {
        for digits in [-1, 0, 5, 10, 20] {
            XCTAssertThrowsError(try code(sha1Seed, 59, "SHA1", digits: digits), "digits \(digits)") { error in
                guard case FynoError.invalidConfig = error else { return XCTFail("got \(error)") }
            }
        }
    }

    func testRejectsInvalidPeriod() {
        for period in [-30, 0] {
            XCTAssertThrowsError(try code(sha1Seed, 59, "SHA1", period: period)) { error in
                guard case FynoError.invalidConfig = error else { return XCTFail("got \(error)") }
            }
        }
    }

    func testRejectsUnsupportedAlgorithm() {
        XCTAssertThrowsError(try code(sha1Seed, 59, "MD5")) { error in
            XCTAssertEqual(error as? FynoError, .unsupportedAlgorithm)
        }
    }

    func testRejectsInvalidTime() {
        for time in [-1, .nan, .infinity] as [TimeInterval] {
            XCTAssertThrowsError(try code(sha1Seed, time, "SHA1")) { error in
                XCTAssertEqual(error as? FynoError, .invalidTime)
            }
        }
    }

    func testRemainingSeconds() {
        XCTAssertEqual(TOTPGenerator.remainingSeconds(time: 0, period: 30), 30)
        XCTAssertEqual(TOTPGenerator.remainingSeconds(time: 59, period: 30), 1)
        XCTAssertEqual(TOTPGenerator.remainingSeconds(time: 60.5, period: 30), 30)
    }
}
