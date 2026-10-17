// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CraveyCore",
    products: [
        .library(name: "CraveyCore", targets: ["CraveyCore"]),
    ],
    targets: [
        .target(name: "CraveyCore"),
        .testTarget(name: "CraveyCoreTests", dependencies: ["CraveyCore"]),
    ]
)
