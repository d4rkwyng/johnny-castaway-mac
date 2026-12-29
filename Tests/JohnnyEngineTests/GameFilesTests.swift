//
//  Johnny Castaway — finding the game files in what someone picked, zips
//  included (synthetic files, CI-safe). GPL-3.0-or-later; see LICENSE.
//

import Fixtures
import Foundation
import Testing
@testable import JohnnyEngine

@Suite final class GameFilesTests {
    let root: URL
    let out: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("jc-files-\(UUID().uuidString)")
        out = root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func at(_ path: String) -> URL { root.appendingPathComponent(path) }
    private func collected(_ name: String) -> [UInt8]? {
        (try? Data(contentsOf: out.appendingPathComponent(name))).map(Array.init)
    }

    /// Zips `folder`'s contents with the system tool.
    private func zip(_ folder: String, to name: String, _ options: String...) throws -> URL {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = at(folder)
        process.arguments = ["-q", "-r"] + options + [at(name).path, "."]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return at(name)
    }

    @Test(arguments: ["-9", "-0"])
    func zipIsOpened(level: String) throws {
        let game = SyntheticGame(marker: 7)
        try game.write(to: at("game/Johnny"), mapName: "resource.map", dataName: "resource.001",
                       sounds: ["SOUND3.WAV"])
        let names = try GameFiles.collect(from: [zip("game", to: "game.ZIP", level)], into: out)
        #expect(names == ["RESOURCE.001", "RESOURCE.MAP", "sound3.wav"])
        #expect(collected("RESOURCE.MAP") == game.map)
        #expect(collected("RESOURCE.001") == game.data)
    }

    @Test func zipInTheChosenFolderIsOpened() throws {
        try SyntheticGame().write(to: at("game"))
        _ = try zip("game", to: "downloads.zip")
        try FileManager.default.createDirectory(at: at("Downloads"), withIntermediateDirectories: true)
        try Data([1]).write(to: at("Downloads/a broken one.zip"))
        try FileManager.default.moveItem(at: at("downloads.zip"), to: at("Downloads/johnny.zip"))
        #expect(try GameFiles.collect(from: [at("Downloads")], into: out) == ["RESOURCE.001", "RESOURCE.MAP"])
    }

    @Test func badZipsAreExplained() throws {
        try SyntheticGame().write(to: at("game"))
        let good = try Data(contentsOf: zip("game", to: "good.zip"))
        try Data([1, 2, 3]).write(to: at("junk.zip"))
        #expect(throws: GameFileError.badZip("junk.zip")) {
            try GameFiles.collect(from: [at("junk.zip")], into: out)
        }
        #expect(throws: GameFileError.badZip("locked.zip")) {
            try GameFiles.collect(from: [zip("game", to: "locked.zip", "-P", "secret")], into: out)
        }
        // Cut short, or with any one byte changed: refused or intact, never
        // a crash and never different contents.
        let game = SyntheticGame()
        for length in stride(from: 0, to: good.count, by: 7) {
            try? FileManager.default.removeItem(at: out)
            try good.prefix(length).write(to: at("cut.zip"))
            #expect(throws: GameFileError.self) { try GameFiles.collect(from: [at("cut.zip")], into: out) }
        }
        for index in stride(from: 0, to: good.count, by: 3) {
            try? FileManager.default.removeItem(at: out)
            var bytes = good
            bytes[index] ^= 0xFF
            try bytes.write(to: at("flipped.zip"))
            _ = try? GameFiles.collect(from: [at("flipped.zip")], into: out)
            if let map = collected("RESOURCE.MAP") { #expect(map == game.map) }
            if let data = collected("RESOURCE.001") { #expect(data == game.data) }
        }
    }

    @Test func installerIsExplained() throws {
        try FileManager.default.createDirectory(at: at("cd"), withIntermediateDirectories: true)
        try Data([1]).write(to: at("cd/Setup.exe"))
        for pick in [at("cd"), at("cd/Setup.exe"), try zip("cd", to: "cd.zip")] {
            #expect(throws: GameFileError.installer) { try GameFiles.collect(from: [pick], into: out) }
        }
    }

    @Test func numberedDownloadsAreAccepted() throws {
        for name in ["RESOURCE (1).MAP", "resource(2).map", "RESOURCE 2.MAP", "Resource-1.map"] {
            #expect(GameFiles.canonicalName(name)?.name == "RESOURCE.MAP", "\(name)")
        }
        for name in ["RESOURCE.MAP.txt", "MYRESOURCE.MAP", "RESOURCE.002", "sound25.wav", "sound.wav"] {
            #expect(GameFiles.canonicalName(name) == nil, "\(name)")
        }
        // The plain name wins, whichever comes first.
        try SyntheticGame(marker: 7).write(to: at("game"))
        try SyntheticGame(marker: 9).write(to: at("game"), mapName: "RESOURCE (1).MAP", dataName: "RESOURCE (1).001")
        try GameFiles.collect(from: [at("game")], into: out)
        #expect(collected("RESOURCE.001")?.last == 7)
    }

    @Test func filesFromTwoSetsAreNotMixed() throws {
        try SyntheticGame().write(to: at("disk/a half set"))
        try FileManager.default.removeItem(at: at("disk/a half set/RESOURCE.001"))
        try Data([1]).write(to: at("disk/a half set/RESOURCE.MAP"))
        let game = SyntheticGame(marker: 7)
        try game.write(to: at("disk/whole"))
        try FileManager.default.createDirectory(at: at("disk/whole/sounds"), withIntermediateDirectories: true)
        try Data([5]).write(to: at("disk/whole/sounds/sound4.wav"))
        try GameFiles.collect(from: [at("disk")], into: out)
        #expect(collected("RESOURCE.MAP") == game.map && collected("RESOURCE.001") == game.data)
        #expect(collected("sound4.wav") == [5])
    }

    @Test func cloudPlaceholderNames() {
        #expect(GameFiles.withoutCloudPlaceholder(at(".RESOURCE.MAP.icloud")).lastPathComponent == "RESOURCE.MAP")
        #expect(GameFiles.withoutCloudPlaceholder(at(".hidden")).lastPathComponent == ".hidden")
    }
}
