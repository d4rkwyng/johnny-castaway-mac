//
//  Johnny Castaway for iOS/iPadOS — import tests (synthetic files; run on
//  the Mac with the rest of the suite).
//

import Foundation
import Testing
@testable import JohnnyKit

@Suite final class AssetImporterTests {
    let root: URL
    let importer: AssetImporter

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("jc-ios-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        importer = AssetImporter(
            installDirectory: root.appendingPathComponent("support/JohnnyCastaway"),
            pendingDirectory: root.appendingPathComponent("pending"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func folder(_ name: String) -> URL { root.appendingPathComponent(name) }
    private func isInstalled(_ outcome: AssetImporter.Outcome) -> Bool {
        if case .installed = outcome { return true }
        return false
    }
    private func installed(_ name: String) -> Data? {
        try? Data(contentsOf: importer.installDirectory.appendingPathComponent(name))
    }

    @Test func folderImport() throws {
        try SyntheticGame().write(to: folder("game"), sounds: ["sound0.wav", "SOUND12.WAV", "sound99.wav"])
        #expect(importer.load() == nil)
        #expect(isInstalled(try importer.add([folder("game")])))
        #expect(importer.load() != nil)
        #expect(installed("sound0.wav") != nil && installed("sound12.wav") != nil)
        #expect(installed("sound99.wav") == nil)
        #expect(importer.pendingFiles.isEmpty)
        let left = try FileManager.default.contentsOfDirectory(atPath: folder("support").path)
        #expect(left == ["JohnnyCastaway"])
    }

    @Test func lowercaseFilesInASubfolder() throws {
        try SyntheticGame().write(
            to: folder("disk/sierra/johnny"), mapName: "resource.map", dataName: "resource.001")
        #expect(isInstalled(try importer.add([folder("disk")])))
        let names = try FileManager.default.contentsOfDirectory(atPath: importer.installDirectory.path)
        #expect(Set(names) == ["RESOURCE.MAP", "RESOURCE.001"])
    }

    @Test func filesPickedOneAtATime() throws {
        try SyntheticGame().write(to: folder("game"))
        guard case .needs(let missing) = try importer.add([folder("game/RESOURCE.MAP")]) else {
            Issue.record("installed with one file"); return
        }
        #expect(missing == ["RESOURCE.001"])
        #expect(importer.pendingFiles == ["RESOURCE.MAP"])
        #expect(isInstalled(try importer.add([folder("game/RESOURCE.001")])))
    }

    @Test func soundsCanBeAddedLaterAndSurviveAReimport() throws {
        try SyntheticGame().write(to: folder("game"))
        _ = try importer.add([folder("game")])
        try Data([9]).write(to: folder("sound3.wav"))
        #expect(isInstalled(try importer.add([folder("sound3.wav")])))
        #expect(installed("sound3.wav") == Data([9]))

        try SyntheticGame(marker: 7).write(to: folder("other"))
        #expect(isInstalled(try importer.add([folder("other")])))
        #expect(installed("RESOURCE.001")?.last == 7)
        #expect(installed("sound3.wav") == Data([9]))
    }

    @Test func wrongFilesKeepTheCurrentInstall() throws {
        try SyntheticGame(marker: 5).write(to: folder("game"))
        _ = try importer.add([folder("game")])
        for (name, game) in [("empty", SyntheticGame.empty),
                             ("junk", SyntheticGame(map: [1, 2, 3], data: [4])),
                             ("partial", SyntheticGame(omitting: ["STAND.ADS"]))] {
            try game.write(to: folder(name))
            #expect(throws: AssetImporter.UnusableFiles.self) { _ = try importer.add([folder(name)]) }
            #expect(importer.pendingFiles.isEmpty)
        }
        #expect(installed("RESOURCE.001")?.last == 5)
        #expect(importer.load() != nil)
    }

    /// A new file can clash with the old install's other file until its own
    /// partner arrives; that used to be reported as a damaged file.
    @Test func replacingASetOneFileAtATime() throws {
        try SyntheticGame(marker: 5).write(to: folder("game"))
        _ = try importer.add([folder("game")])
        // Different offsets, so the two maps don't fit each other's data.
        let other = SyntheticGame(marker: 7, padding: 100)
        try other.write(to: folder("other"))

        guard case .needs(let missing) = try importer.add([folder("other/RESOURCE.MAP")]) else {
            Issue.record("installed a mixed set"); return
        }
        #expect(missing == ["RESOURCE.001"])
        #expect(installed("RESOURCE.001")?.last == 5)
        #expect(isInstalled(try importer.add([folder("other/RESOURCE.001")])))
        #expect(installed("RESOURCE.001")?.last == 7)
    }

    @Test func damagedInstallIsExplained() throws {
        #expect(importer.damagedInstallMessage == nil)
        try SyntheticGame().write(to: folder("game"))
        _ = try importer.add([folder("game")])
        #expect(importer.damagedInstallMessage == nil)
        try Data([1]).write(to: importer.installDirectory.appendingPathComponent("RESOURCE.001"))
        #expect(importer.damagedInstallMessage != nil)
        #expect(isInstalled(try importer.add([folder("game")])))
        #expect(importer.damagedInstallMessage == nil)
    }

    @Test func removalLeavesNothingBehind() throws {
        #expect(!importer.isInstalled)
        try importer.removeInstall()
        try SyntheticGame().write(to: folder("game"), sounds: ["sound0.wav"])
        _ = try importer.add([folder("game")])
        // Half of a new pair, still waiting for the other half.
        try SyntheticGame(marker: 7, padding: 100).write(to: folder("other"))
        _ = try importer.add([folder("other/RESOURCE.MAP")])
        #expect(importer.isInstalled && !importer.pendingFiles.isEmpty)

        try importer.removeInstall()
        #expect(!importer.isInstalled && importer.pendingFiles.isEmpty)
        #expect(importer.load() == nil && importer.damagedInstallMessage == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder("support").path).isEmpty)
        // The originals stay, and can be added again.
        #expect(isInstalled(try importer.add([folder("game")])))
    }

    @Test func aDamagedInstallCanBeRemoved() throws {
        try SyntheticGame().write(to: folder("game"))
        _ = try importer.add([folder("game")])
        try Data([1]).write(to: importer.installDirectory.appendingPathComponent("RESOURCE.001"))
        try importer.removeInstall()
        #expect(importer.damagedInstallMessage == nil)
    }

    /// Files off a CD can't be written to, and Finder can lock files. A copy
    /// that is locked as well could never be replaced or cleared away.
    @Test func lockedAndLinkedFilesBecomePlainCopies() throws {
        try SyntheticGame(marker: 1).write(to: folder("game"))
        let map = folder("game/RESOURCE.MAP"), data = folder("game/RESOURCE.001")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: map.path)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: data.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: data.path) }
        try FileManager.default.createDirectory(at: folder("links"), withIntermediateDirectories: true)
        for file in [map, data] {
            try FileManager.default.createSymbolicLink(
                at: folder("links/\(file.lastPathComponent)"), withDestinationURL: file)
        }
        for pick in ["game", "links", "game"] {
            #expect(isInstalled(try importer.add([folder(pick)])))
            #expect(importer.pendingFiles.isEmpty)
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder("support").path) == ["JohnnyCastaway"])
            for name in AssetImporter.requiredFiles {
                let copy = importer.installDirectory.appendingPathComponent(name)
                let found = try FileManager.default.attributesOfItem(atPath: copy.path)
                #expect(found[.type] as? FileAttributeType == .typeRegular)
                #expect(found[.immutable] as? Bool != true)
                #expect(FileManager.default.isWritableFile(atPath: copy.path))
            }
        }
    }

    @Test func unrelatedPickIsExplained() throws {
        try Data([1]).write(to: folder("holiday.jpg"))
        #expect(throws: ImportError.nothingFound) { _ = try importer.add([folder("holiday.jpg")]) }
        #expect(importer.pendingFiles.isEmpty)
    }
}
