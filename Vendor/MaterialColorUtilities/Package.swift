// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MaterialColorUtilities",
    products: [.library(name: "MaterialColorUtilities", targets: ["MaterialColorUtilities"])],
    targets: [.target(name: "MaterialColorUtilities")],
    swiftLanguageModes: [.v5]
)
