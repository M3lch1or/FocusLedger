// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusLedger",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FocusLedgerCore", targets: ["FocusLedgerCore"]),
        .executable(name: "FocusLedger", targets: ["FocusLedger"]),
    ],
    dependencies: [
        .package(path: "Vendor/ColorSelector"),
        .package(path: "Vendor/MaterialColorUtilities"),
    ],
    targets: [
        .target(name: "FocusLedgerCore", dependencies: ["MaterialColorUtilities"]),
        .executableTarget(
            name: "FocusLedger",
            dependencies: ["FocusLedgerCore", "ColorSelector"]
        ),
        .testTarget(
            name: "FocusLedgerCoreTests",
            dependencies: ["FocusLedgerCore"]
        ),
        .testTarget(
            name: "FocusLedgerTests",
            dependencies: ["FocusLedger", "FocusLedgerCore"]
        ),
    ]
)
