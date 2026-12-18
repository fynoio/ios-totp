// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "FynoTOTP",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "FynoTOTP",
            targets: ["FynoTOTP"]
        )
    ],
    dependencies: [
        // Mirrors the podspec's `~> 2.7.5` constraint. 2.7.8 is the first FMDB release with SPM support.
        .package(url: "https://github.com/ccgus/fmdb", .upToNextMinor(from: "2.7.8"))
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "FynoTOTP",
            dependencies: [
                .product(name: "FMDB", package: "fmdb")
            ],
            resources: [
                .copy("PrivacyInfo.xcprivacy")
            ]
        ),
        .testTarget(
            name: "FynoTOTPTests",
            dependencies: ["FynoTOTP"]
        )
    ]
)
