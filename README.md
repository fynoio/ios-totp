# Fyno TOTP SDK – iOS (Swift) Technical Documentation

## Overview

The **Fyno TOTP SDK for iOS** provides secure Time-based One-Time Password (TOTP) generation and tenant management. It supports tenant enrollment, secure secret storage using the iOS Keychain, configurable TOTP parameters, and OTP generation compliant with **RFC 6238**.

**Module Name:** `FynoTOTP`  
**Minimum iOS Version:** iOS 15  
**Target iOS Version:** iOS 16+  
**Language:** Swift

---

## Table of Contents

1. Installation
2. Core Components
3. API Reference
4. Usage Examples
5. Data Models
6. Error Handling
7. Security Considerations

---

## Installation

### Swift Package Manager (recommended)

**Xcode:** File → Add Package Dependencies… → enter

```
https://github.com/fynoio/ios-totp
```

Choose "Up to Next Major Version", then add the `FynoTOTP` library to your app target.

**Package.swift:**

```swift
dependencies: [
    .package(url: "https://github.com/fynoio/ios-totp", from: "1.1.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "FynoTOTP", package: "ios-totp")
        ]
    )
]
```

Requires Xcode 15 or later (swift-tools-version 5.9).

### CocoaPods (deprecated)

CocoaPods trunk becomes read-only on December 2, 2026 ([announcement](https://blog.cocoapods.org/CocoaPods-Specs-Repo/)), so new releases will only be published through Swift Package Manager. Existing versions can still be installed with:

```ruby
pod 'FynoTOTP'
```

### Migrating from CocoaPods to SPM

1. Remove `pod 'FynoTOTP'` from your `Podfile`, then run `pod install` (or `pod deintegrate` if FynoTOTP was your only pod).
2. If FMDB was only in your Podfile because of FynoTOTP, remove it too. SPM pulls it in automatically.
3. Open the `.xcworkspace` (or the `.xcodeproj` if you deintegrated) and add the package as described above.
4. Clean the build folder (⇧⌘K) and build. `import FynoTOTP` stays the same; see [Upgrading to 1.1](#upgrading-to-11) for the behaviour changes in this release.

Data persists across the migration: the SQLite database (`FynoTotp.sqlite`) and Keychain secrets live in your app's sandbox, so registered tenants stay as they are. On first launch, 1.1 moves the database from `Documents/` to `Application Support/FynoTOTP/` and migrates Keychain items automatically.

---

## Core Components

### FynoTOTP Class

The main entry point for all SDK operations.

**Responsibilities:**

- SDK initialization
- Tenant registration, activation and revocation
- Secure secret storage using Keychain
- TOTP generation

**Initializer:**

```swift
let fynoTotp = FynoTOTP()

// To generate codes from an app extension or while the device is locked:
let fynoTotp = FynoTOTP(
    keychainAccessGroup: "TEAMID.com.example.shared",
    keychainAccessibility: .afterFirstUnlockThisDeviceOnly
)
```

Instances are lightweight. All instances share one database connection and one serial work queue, so calls run in the order they're made.

**Threading:** every completion handler is called on the main queue. Each method also has an `async throws` version, except `deleteTenantData`.

---

## API Reference

### initFynoConfig

Initializes the SDK with workspace and user identifiers. The device UUID is generated once and kept.

```swift
func initFynoConfig(
    wsid: String,
    distinctId: String,
    completion: @escaping (Result<Void, Error>) -> Void
)
```

---

### getDeviceUuid

Returns the UUID identifying this app install (for `CompletionRequest.deviceUuid`), creating it if needed.

```swift
func getDeviceUuid(completion: @escaping (Result<String, Error>) -> Void)
```

---

### registerTenant

Registers a tenant and securely stores the TOTP secret. Registering an existing tenant again updates its label and secret and keeps its config.

```swift
func registerTenant(
    tenantId: String,
    tenantLabel: String,
    totpToken: String,
    completion: @escaping (Result<Void, Error>) -> Void
)
```

Fails with `FynoError.invalidTenantId` or `.invalidSecret` for empty input.

---

### setConfig

Sets the TOTP configuration for a registered tenant.

```swift
func setConfig(
    tenantId: String,
    config: TotpConfig,
    completion: @escaping (Result<Void, Error>) -> Void
)
```

`digits` must be 6–9, `period` greater than 0, and `algorithm` one of `SHA1`, `SHA256`, `SHA512`; otherwise it fails with `FynoError.invalidConfig` or `.unsupportedAlgorithm`. Fails with `FynoError.tenantNotFound` if the tenant isn't registered.

---

### setTenantActive

Activates or deactivates a tenant without deleting its secret.

```swift
func setTenantActive(
    tenantId: String,
    isActive: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
)
```

---

### fetchActiveTenants

Fetches the active tenants, in registration order.

```swift
func fetchActiveTenants(
    completion: @escaping (Result<[ActiveTenant], Error>) -> Void
)
```

---

### getTotpCode

Generates the current code along with how long it remains valid.

```swift
func getTotpCode(
    tenantId: String,
    completion: @escaping (Result<TotpCode, Error>) -> Void
)
```

### getTotp

Same as `getTotpCode`, returning only the code string.

```swift
func getTotp(
    tenantId: String,
    completion: @escaping (Result<String?, Error>) -> Void
)
```

Both fail with `FynoError.tenantNotFound`, `.tenantInactive` or `.configMissing` (no `setConfig` yet), and with `KeychainError.deviceLocked` if the secret can't be read while the device is locked.

---

### setClockOffset

Corrects for a wrong device clock. Pass `serverTime - deviceTime` in seconds, or `0` to reset. Applies to all instances.

```swift
func setClockOffset(_ seconds: TimeInterval)
```

---

### deleteTenantData

Deletes the tenant's data and stored secret. The completion is optional.

```swift
func deleteTenantData(
    tenantId: String,
    completion: ((Result<Void, Error>) -> Void)? = nil
)
```

---

## Usage Example

```swift
let fynoTotp = FynoTOTP()

Task {
    do {
        try await fynoTotp.initFynoConfig(wsid: "ws_123", distinctId: "user_42")
        try await fynoTotp.registerTenant(tenantId: "acme", tenantLabel: "Acme Bank", totpToken: token)
        try await fynoTotp.setConfig(tenantId: "acme",
                                     config: TotpConfig(digits: 6, period: 30, algorithm: "SHA1"))

        let totp = try await fynoTotp.getTotpCode(tenantId: "acme")
        print("\(totp.code), valid for \(totp.remainingSeconds)s")
    } catch {
        print(error.localizedDescription)
    }
}
```

---

## Data Models

### TotpConfig

```swift
struct TotpConfig: Codable, Hashable, Sendable {
    let digits: Int
    let period: Int
    let algorithm: String
}
```

### TotpCode

```swift
struct TotpCode: Hashable, Sendable {
    let code: String
    let period: Int
    let remainingSeconds: Int
    let expiresAt: Date
}
```

### ActiveTenant

```swift
struct ActiveTenant: Hashable, Identifiable, Sendable {
    let tenantId: String
    let tenantLabel: String
    let config: TotpConfig?
}
```

`CompletionRequest`, `RegistrationRequest`, `SuccessResponse` and `ErrorResponse` are `Codable` and have public initializers.

---

## Error Handling

Both error types conform to `LocalizedError`, so `error.localizedDescription` gives a readable message.

### FynoError

```swift
enum FynoError: Error, Equatable {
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
```

### KeychainError

```swift
enum KeychainError: Error, Equatable {
    case itemNotFound
    case unexpectedData
    case deviceLocked
    case unhandledError(status: OSStatus)
}
```

---

## Security Considerations

- Secrets are stored in the iOS Keychain, scoped to the `io.fyno.totp` service, and never leave the device (`ThisDeviceOnly`).
- The database lives in `Application Support/FynoTOTP/` and is excluded from backups, since the secrets it refers to are never restored.
- Keychain items outlive app deletion. On a fresh install or reinstall the SDK clears secrets left by the previous install. This is skipped when a `keychainAccessGroup` is set, because other apps or extensions in the group may still use them.
- RFC 6238 compliant TOTP generation, verified against the RFC test vectors
- HMAC SHA1 / SHA256 / SHA512 support
- Ships a privacy manifest (`PrivacyInfo.xcprivacy`); the SDK collects no data and makes no network requests.

---

## Upgrading to 1.1

Existing call sites compile unchanged, but some behaviour changed:

- **`getTotp` fails instead of returning `nil`** for unknown tenants (`FynoError.tenantNotFound`), inactive tenants (`.tenantInactive`) and tenants without a config (`.configMissing`). Previously a missing config crashed the app.
- **Database errors are reported.** `initFynoConfig`, `registerTenant` and `setConfig` used to report success even when the write failed; `setConfig` on an unregistered tenant now fails with `.tenantNotFound`.
- **`deleteTenantData` runs in the background.** It's ordered before any later SDK call, so a following `fetchActiveTenants` won't see the deleted tenant.
- **Invalid configs are rejected** by `setConfig` (they used to crash `getTotp`).
- `DatabaseHelper`, `KeyStorage` and `TotpData` are no longer public.

---

## Changelog

### Version 1.1.0

- Swift Package Manager support; CocoaPods is deprecated.
- Fixed crashes on missing or invalid configs, on re-registering a tenant, and on database open failures.
- Re-registering a tenant keeps its config.
- Database errors are reported instead of silently ignored; registration is atomic.
- Keychain items are scoped to the SDK's service and updated in place.
- Database moved to Application Support and excluded from backups.
- Secrets left by a previous install are cleared.
- New: `getTotpCode` (with countdown), `getDeviceUuid`, `setTenantActive`, `setClockOffset`, async/await API, Keychain access group and accessibility options.
- Privacy manifest.
- Minimum iOS version raised to 15 (Xcode 27 can't build for older versions).
- TOTP codes can have 6–9 digits.

### Version 1.0.0

- Initial iOS TOTP release
