// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusLedger",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FocusLedgerCore", targets: ["FocusLedgerCore"]),
        .executable(name: "FocusLedger", targets: ["FocusLedger"]),
    ],
    targets: [
        .target(name: "FocusLedgerCore"),
        .executableTarget(
            name: "FocusLedger",
            dependencies: ["FocusLedgerCore"]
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
