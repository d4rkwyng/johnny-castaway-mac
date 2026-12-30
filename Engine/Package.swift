// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CastawayEngine",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [
        .library(name: "CastawayEngine", targets: ["CastawayEngine"]),
        .executable(name: "castaway-tool", targets: ["castaway-tool"]),
    ],
    targets: [
        .target(name: "CastawayEngine"),
        .executableTarget(name: "castaway-tool", dependencies: ["CastawayEngine"]),
        .testTarget(name: "CastawayEngineTests", dependencies: ["CastawayEngine"]),
    ]
)
