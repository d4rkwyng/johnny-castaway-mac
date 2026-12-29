// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "johnny-castaway-mac",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "JohnnyEngine", targets: ["JohnnyEngine"]),
        // iOS/iPadOS renderer glue (UIKit + AVFoundation), the iOS twin of
        // JohnnyEngineAppKit. Consumed by ios/JohnnyCastaway.xcodeproj.
        .library(name: "JohnnyEngineUIKit", targets: ["JohnnyEngineUIKit"]),
        .executable(name: "jctool", targets: ["jctool"]),
        .executable(name: "JohnnyDemo", targets: ["JohnnyDemo"]),
        // Built as a dylib, then assembled into JohnnyCastaway.saver by
        // Scripts/build-saver.sh (SwiftPM cannot produce .saver bundles).
        .library(name: "JohnnySaver", type: .dynamic, targets: ["JohnnySaver"]),
    ],
    targets: [
        // Pure Swift engine: resource parsing, software rendering, TTM/ADS
        // interpreters, island/walk/story logic. Foundation-only — no AppKit.
        .target(name: "JohnnyEngine"),

        // CLI: dump/extract/disasm/render/verify against the original
        // RESOURCE.MAP + RESOURCE.001 files.
        .executableTarget(
            name: "jctool",
            dependencies: ["JohnnyEngine"]
        ),

        // AppKit/AVFoundation glue shared by the demo app and the
        // screensaver: frame→CGImage bridging, WAV sample playback,
        // asset directory discovery/import.
        .target(
            name: "JohnnyEngineAppKit",
            dependencies: ["JohnnyEngine"]
        ),

        // UIKit/AVFoundation glue for the iOS app: frame→CGImage, WAV
        // playback, Application Support asset import, the engine host
        // view. Builds for macOS too (UIKit-guarded) so `swift build`
        // stays green.
        .target(
            name: "JohnnyEngineUIKit",
            dependencies: ["JohnnyEngine"]
        ),

        // Windowed demo/debug app: play a single TTM or ADS scene with
        // pause/step/speed controls. `swift run JohnnyDemo help`.
        .executableTarget(
            name: "JohnnyDemo",
            dependencies: ["JohnnyEngine", "JohnnyEngineAppKit"]
        ),

        // The screensaver view + configure sheet (ScreenSaver framework).
        .target(
            name: "JohnnySaver",
            dependencies: ["JohnnyEngine", "JohnnyEngineAppKit"]
        ),

        // Synthetic resource files shared by the tests (no original bytes).
        .target(name: "Fixtures", path: "Tests/Fixtures"),

        // CI-safe unit tests using synthetic fixtures (no copyrighted bytes).
        .testTarget(
            name: "JohnnyEngineTests",
            dependencies: ["JohnnyEngine", "Fixtures"]
        ),

        // The iOS importer, on the Mac.
        .testTarget(
            name: "JohnnyEngineUIKitTests",
            dependencies: ["JohnnyEngineUIKit", "Fixtures"]
        ),

        // Asset import staging/validation, on synthetic files in a
        // temporary directory.
        .testTarget(
            name: "JohnnyEngineAppKitTests",
            dependencies: ["JohnnyEngineAppKit", "JohnnyEngine", "Fixtures"]
        ),

        // Tests that require the original game files; skipped unless
        // JC_ASSET_DIR points at a directory containing them.
        .testTarget(
            name: "AssetTests",
            dependencies: ["JohnnyEngine"],
            resources: [.copy("Goldens")]
        ),
    ]
)
