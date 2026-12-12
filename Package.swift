// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "Mufflr",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Mufflr", targets: ["MufflrApp"]),
        .library(name: "MufflrCore", targets: ["MufflrCore"]),
    ],
    targets: [
        // Device-independent model: capabilities, commands, driver and transport protocols.
        .target(name: "MufflrCore", swiftSettings: swiftSettings),

        // Drivers. One target per protocol family.
        .target(name: "MufflrBose", dependencies: ["MufflrCore"], swiftSettings: swiftSettings),

        // Classic Bluetooth discovery and the RFCOMM transport.
        .target(name: "MufflrBluetooth", dependencies: ["MufflrCore"], swiftSettings: swiftSettings),

        // The menu bar app.
        .executableTarget(
            name: "MufflrApp",
            dependencies: ["MufflrCore", "MufflrBose", "MufflrBluetooth"],
            swiftSettings: swiftSettings
        ),

        .testTarget(name: "MufflrCoreTests", dependencies: ["MufflrCore"], swiftSettings: swiftSettings),
        .testTarget(
            name: "MufflrBoseTests",
            dependencies: ["MufflrBose", "MufflrCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
