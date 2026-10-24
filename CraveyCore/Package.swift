// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CraveyCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(name: "CraveyCore", targets: ["CraveyCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
    ],
    targets: [
        .target(
            name: "CraveyCore",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .testTarget(name: "CraveyCoreTests", dependencies: ["CraveyCore"]),
    ]
)
