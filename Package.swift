// swift-tools-version: 5.9
import PackageDescription

let engine = Target.Dependency.product(name: "CastawayEngine", package: "castaway-engine")

let package = Package(
    name: "johnny-castaway-mac",
    platforms: [
        .macOS(.v12),
        .iOS(.v17)
    ],
    products: [
        // Everything the iOS app needs. Consumed by ios/JohnnyCastaway.xcodeproj.
        .library(name: "JohnnyKit", targets: ["JohnnyKit"]),
        .executable(name: "JohnnyDemo", targets: ["JohnnyDemo"]),
        // Built as a dylib, then assembled into JohnnyCastaway.saver by
        // Scripts/build-saver.sh (SwiftPM cannot produce .saver bundles).
        .library(name: "JohnnySaver", type: .dynamic, targets: ["JohnnySaver"]),
    ],
    dependencies: [
        // Reads the original game files and plays the show.
        .package(
            url: "https://github.com/d4rkwyng/castaway-engine",
            revision: "fe17bafb1fced71ed3770bf1c5a61a1c8de5e06c"),
    ],
    targets: [
        // What the Mac app, the screensaver and the iOS app share: running
        // the show, sound, the saved story and importing the game files.
        .target(name: "JohnnyKit", dependencies: [engine]),

        // The windowed Mac app. `swift run JohnnyDemo help`.
        .executableTarget(name: "JohnnyDemo", dependencies: ["JohnnyKit", engine]),

        // The screensaver view + configure sheet (ScreenSaver framework).
        .target(name: "JohnnySaver", dependencies: ["JohnnyKit", engine]),

        // Made-up game files; no copyrighted bytes. Tests that need the
        // original files are skipped unless JC_ASSET_DIR points at them.
        .testTarget(name: "JohnnyKitTests", dependencies: ["JohnnyKit", engine]),
    ]
)
