// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VocalCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "VocalCore", targets: ["VocalCore"]),
    ],
    dependencies: [
        // Lock-free indices for the audio ring buffer; `Synchronization` needs macOS 15.
        .package(url: "https://github.com/apple/swift-atomics", from: "1.2.0"),
    ],
    targets: [
        .target(name: "VocalCore", dependencies: [.product(name: "Atomics", package: "swift-atomics")]),
        .testTarget(name: "VocalCoreTests", dependencies: ["VocalCore"]),
        .testTarget(name: "VocalCoreSlowTests", dependencies: ["VocalCore"]),
    ]
)
