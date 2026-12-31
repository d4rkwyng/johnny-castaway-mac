//
//  Johnny Castaway for macOS — asset import tests (synthetic files, CI-safe).
//

import Foundation
import Testing
@testable import JohnnyKit

@Suite struct AssetLocatorTests {

    static let validMap = SyntheticGame().map
    /// Complete game data ending in `marker`.
    static func data(_ marker: UInt8) -> [UInt8] { SyntheticGame(marker: marker).data }

    let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("jc-import-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func makeSource(_ name: String, map: [UInt8], data: [UInt8], sound: Bool = false) throws -> URL {
        let dir = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(map).write(to: dir.appendingPathComponent("RESOURCE.MAP"))
        try Data(data).write(to: dir.appendingPathComponent("RESOURCE.001"))
        if sound {
            try Data([1, 2, 3]).write(to: dir.appendingPathComponent("sound0.wav"))
        }
        return dir
    }

    private func contents(_ url: URL) throws -> [UInt8] {
        Array(try Data(contentsOf: url))
    }

    @Test func freshInstall() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let src = try makeSource("good", map: Self.validMap, data: Self.data(0xAA), sound: true)
        let dest = root.appendingPathComponent("installed")

        try AssetLocator.install(from: src, into: dest)

        #expect(AssetLocator.containsAssets(dest))
        #expect(try contents(dest.appendingPathComponent("RESOURCE.001")) == Self.data(0xAA))
        #expect(FileManager.default.fileExists(atPath: dest.appendingPathComponent("sound0.wav").path))
    }

    @Test func removalTakesEveryCopy() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let src = try makeSource("good", map: Self.validMap, data: Self.data(0xAA), sound: true)
        let saver = root.appendingPathComponent("saver"), own = root.appendingPathComponent("own")
        try AssetLocator.install(from: src, into: own)
        // Without a copy for the screensaver, and then with one.
        try AssetLocator.removeInstalls(at: [saver, own])
        #expect(!FileManager.default.fileExists(atPath: own.path))
        for folder in [saver, own] { try AssetLocator.install(from: src, into: folder) }
        try AssetLocator.removeInstalls(at: [saver, own])
        for folder in [saver, own] { #expect(!FileManager.default.fileExists(atPath: folder.path)) }
        #expect(AssetLocator.containsAssets(src))
    }

    /// Our own copy has to stay when the screensaver's can't be removed.
    @Test func refusedRemovalKeepsOurCopy() throws {
        let fm = FileManager.default
        defer { try? fm.removeItem(at: root) }
        let src = try makeSource("good", map: Self.validMap, data: Self.data(0xAA))
        let saver = root.appendingPathComponent("saver"), own = root.appendingPathComponent("own")
        for folder in [saver, own] { try AssetLocator.install(from: src, into: folder) }
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: saver.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: saver.path) }
        #expect(throws: (any Error).self) { try AssetLocator.removeInstalls(at: [saver, own]) }
        #expect(AssetLocator.containsAssets(own))
    }

    @Test func validReimportReplacesPrevious() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let dest = root.appendingPathComponent("installed")
        try AssetLocator.install(
            from: try makeSource("v1", map: Self.validMap, data: Self.data(0x01), sound: true), into: dest)
        try AssetLocator.install(
            from: try makeSource("v2", map: Self.validMap, data: Self.data(0x02)), into: dest)

        #expect(try contents(dest.appendingPathComponent("RESOURCE.001")) == Self.data(0x02))
        // The sound files were added by hand, and a new pair doesn't undo that.
        #expect(FileManager.default.fileExists(atPath: dest.appendingPathComponent("sound0.wav").path))
        // No staging directories left behind.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix(".") }
        #expect(leftovers.isEmpty)
    }

    @Test func unparseableImportLeavesPreviousInstallIntact() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let dest = root.appendingPathComponent("installed")
        try AssetLocator.install(
            from: try makeSource("good", map: Self.validMap, data: Self.data(0xAA)), into: dest)

        // Truncated map: fails to parse.
        let bad = try makeSource("bad", map: [0, 1, 2], data: [0xBB])
        #expect(throws: (any Error).self) {
            try AssetLocator.install(from: bad, into: dest)
        }

        #expect(try contents(dest.appendingPathComponent("RESOURCE.MAP")) == Self.validMap)
        #expect(try contents(dest.appendingPathComponent("RESOURCE.001")) == Self.data(0xAA))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0.hasPrefix(".") }
        #expect(leftovers.isEmpty)
    }

    @Test func missingFileImportLeavesPreviousInstallIntact() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let dest = root.appendingPathComponent("installed")
        try AssetLocator.install(
            from: try makeSource("good", map: Self.validMap, data: Self.data(0xAA)), into: dest)

        let incomplete = root.appendingPathComponent("incomplete")
        try FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
        try Data(Self.validMap).write(to: incomplete.appendingPathComponent("RESOURCE.MAP"))

        #expect(throws: (any Error).self) {
            try AssetLocator.install(from: incomplete, into: dest)
        }
        #expect(try contents(dest.appendingPathComponent("RESOURCE.001")) == Self.data(0xAA))
    }

    @Test func parseableButEmptyImportIsRefused() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let bad = try makeSource("empty", map: SyntheticGame.empty.map, data: SyntheticGame.empty.data)
        let dest = root.appendingPathComponent("installed")
        #expect(throws: (any Error).self) { try AssetLocator.install(from: bad, into: dest) }
        #expect(!FileManager.default.fileExists(atPath: dest.path))
    }

    /// Sounds can come later, on their own, but not without a game.
    @Test func soundsAloneJoinAnInstall() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let dest = root.appendingPathComponent("installed")
        let sounds = root.appendingPathComponent("sounds")
        try FileManager.default.createDirectory(at: sounds, withIntermediateDirectories: true)
        try Data([9]).write(to: sounds.appendingPathComponent("sound3.wav"))
        #expect(throws: (any Error).self) { try AssetLocator.install(from: sounds, into: dest) }

        try AssetLocator.install(from: try makeSource("game", map: Self.validMap, data: Self.data(4)), into: dest)
        let staging = try AssetLocator.gather([sounds], acceptingSoundsAlone: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        try AssetLocator.install(from: staging, into: dest)
        #expect(try contents(dest.appendingPathComponent("RESOURCE.001")) == Self.data(4))
        #expect(try contents(dest.appendingPathComponent("sound3.wav")) == [9])
    }

    /// The folder, one above it, both files, or either file alone.
    @Test func gatherLooksAroundThePick() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let game = try makeSource("disk/sierra", map: Self.validMap, data: Self.data(1), sound: true)
        let map = game.appendingPathComponent("RESOURCE.MAP")
        let data = game.appendingPathComponent("RESOURCE.001")
        for pick in [[game], [root], [map, data], [map], [data]] {
            let staging = try AssetLocator.gather(pick)
            defer { try? FileManager.default.removeItem(at: staging) }
            #expect(try contents(staging.appendingPathComponent("RESOURCE.MAP")) == Self.validMap)
            #expect(try contents(staging.appendingPathComponent("RESOURCE.001")) == Self.data(1))
        }
    }

    @Test func incompletePicksAreExplained() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let game = try makeSource("half", map: Self.validMap, data: [], sound: true)
        try FileManager.default.removeItem(at: game.appendingPathComponent("RESOURCE.001"))
        #expect(throws: ImportError.missing("RESOURCE.001")) { try AssetLocator.gather([game]) }
        try FileManager.default.removeItem(at: game.appendingPathComponent("RESOURCE.MAP"))
        #expect(throws: ImportError.nothingFound) { try AssetLocator.gather([game]) }
        #expect(throws: ImportError.nothingFound) { try AssetLocator.gather([root.appendingPathComponent("nowhere")]) }
    }
}
