// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VocalCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "VocalCore", targets: ["VocalCore"]),
    ],
    targets: [
        .target(name: "VocalCore"),
        .testTarget(name: "VocalCoreTests", dependencies: ["VocalCore"]),
        .testTarget(name: "VocalCoreSlowTests", dependencies: ["VocalCore"]),
    ]
)
