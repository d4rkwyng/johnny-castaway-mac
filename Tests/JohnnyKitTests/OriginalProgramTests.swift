//
//  Johnny Castaway — taking the game files out of the original programs.
//  The last tests need those programs; see JC_ASSET_DIR.
//

import Foundation
import Testing
@testable import JohnnyKit

private let sounds = Set(MadeUpInstaller.soundNumbers.map { "sound\($0 == 25 ? 0 : $0).wav" })
private let everything = sounds.union(GameFileFinder.required)

private func checksum(_ data: Data) -> Int {
    let (a, b) = data.reduce((1, 0)) { sums, byte in
        let a = (sums.0 + Int(byte)) % 65521
        return (a, (sums.1 + a) % 65521)
    }
    return b << 16 | a
}

@Suite final class OriginalProgramTests {
    let root: URL
    let out: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("jc-program-\(UUID().uuidString)")
        out = root.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func at(_ path: String) -> URL { root.appendingPathComponent(path) }

    private func write(_ data: Data, _ path: String) throws -> URL {
        try FileManager.default.createDirectory(
            at: at(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: at(path))
        return at(path)
    }

    private func collected(_ name: String) -> Data? { try? Data(contentsOf: out.appendingPathComponent(name)) }

    @Test func installerHoldsEverything() throws {
        let files = OriginalProgram.gameFiles(in: MadeUpInstaller.installer)
        #expect(Set(files.keys) == everything)
        let index = try #require(files["RESOURCE.MAP"]), volume = try #require(files["RESOURCE.001"])
        #expect(index.count == MadeUpInstaller.indexLength && checksum(index) == MadeUpInstaller.indexChecksum)
        #expect(volume.count == MadeUpInstaller.volumeLength && checksum(volume) == MadeUpInstaller.volumeChecksum)
    }

    /// Versions store the sounds in different orders. The names count.
    @Test func soundsGoByName() throws {
        let files = OriginalProgram.gameFiles(in: MadeUpInstaller.programAlone)
        #expect(Set(files.keys) == sounds)
        for number in MadeUpInstaller.soundNumbers {
            let wave = try #require(files["sound\(number == 25 ? 0 : number).wav"])
            // Each made-up sound is 90 bytes and its number long, after 44 of header.
            #expect(wave.count == 44 + 90 + number)
            #expect(wave[44] == UInt8(number * 7 % 256))
        }
    }

    /// Never a crash, and never different contents for the RESOURCE files.
    @Test func damagedProgramsAreHarmless() {
        for whole in [MadeUpInstaller.installer, MadeUpInstaller.programAlone] {
            for length in stride(from: 0, to: whole.count, by: 41) {
                _ = OriginalProgram.gameFiles(in: whole.prefix(length))
            }
            for index in stride(from: 0, to: whole.count, by: 17) {
                var bytes = whole
                bytes[index] ^= 0xFF
                let files = OriginalProgram.gameFiles(in: bytes)
                if let volume = files["RESOURCE.001"] { #expect(checksum(volume) == MadeUpInstaller.volumeChecksum) }
            }
        }
    }

    @Test func foundInFoldersAndZips() throws {
        let installer = try write(MadeUpInstaller.installer, "Downloads/johnnycastaway.exe")
        _ = try write(Data("MZ, something else".utf8), "Downloads/another.exe")
        for pick in [installer, at("Downloads")] {
            try? FileManager.default.removeItem(at: out)
            #expect(Set(try GameFileFinder.collect(from: [pick], into: out)) == everything)
        }
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-q", "-j", at("johnny.zip").path, installer.path]
        try zip.run()
        zip.waitUntilExit()
        try? FileManager.default.removeItem(at: out)
        #expect(Set(try GameFileFinder.collect(from: [at("johnny.zip")], into: out)) == everything)
    }

    /// The folder of an installed screensaver: the pictures, and the sounds
    /// inside the program.
    @Test func soundsJoinSeparateGameFiles() throws {
        let game = SyntheticGame(marker: 7)
        try game.write(to: at("SIERRA"), sounds: [])
        let program = try write(MadeUpInstaller.programAlone, "SIERRA/SCRANTIC.SCR")
        let picks = [[at("SIERRA")], [program, at("SIERRA/RESOURCE.MAP"), at("SIERRA/RESOURCE.001")]]
        for pick in picks {
            try? FileManager.default.removeItem(at: out)
            #expect(Set(try GameFileFinder.collect(from: pick, into: out)) == everything)
            #expect(collected("RESOURCE.001") == Data(game.data))
        }
    }

    @Test func separateFilesWin() throws {
        let game = SyntheticGame(marker: 7)
        try game.write(to: at("game"), sounds: ["sound3.wav"])
        _ = try write(MadeUpInstaller.installer, "game/johnnycastaway.exe")
        try GameFileFinder.collect(from: [at("game")], into: out)
        #expect(collected("RESOURCE.001") == Data(game.data))
        #expect(collected("sound3.wav") == Data([1, 2, 3]))
        // But half a set is replaced as a whole.
        try FileManager.default.removeItem(at: at("game/RESOURCE.001"))
        try? FileManager.default.removeItem(at: out)
        try GameFileFinder.collect(from: [at("game")], into: out)
        #expect(collected("RESOURCE.MAP").map(checksum) == MadeUpInstaller.indexChecksum)
        #expect(collected("RESOURCE.001").map(checksum) == MadeUpInstaller.volumeChecksum)
    }

    /// Someone who already has the pictures adds only the program.
    @Test func soundsAreAddedToAnInstall() throws {
        let importer = AssetImporter(
            installDirectory: at("support/JohnnyCastaway"), pendingDirectory: at("pending"))
        try SyntheticGame(marker: 7).write(to: at("game"))
        _ = try importer.add([at("game")])
        let program = try write(MadeUpInstaller.programAlone, "SCRANTIC.EXE")
        guard case .installed(let assets) = try importer.add([program]) else {
            Issue.record("not installed"); return
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: assets.directory.path)
        #expect(Set(names) == everything)
    }

    // MARK: - The real ones

    private static let originals: URL? = ProcessInfo.processInfo.environment["JC_ASSET_DIR"]
        .map { URL(fileURLWithPath: $0) }
    private static func original(_ name: String) -> Data? {
        originals.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }
    }

    @Test(.enabled(if: original("johnnycastaway.exe") != nil))
    func realInstaller() throws {
        let start = Date()
        let files = OriginalProgram.gameFiles(in: try #require(Self.original("johnnycastaway.exe")))
        print("read the installer in \(Date().timeIntervalSince(start)) s")
        for name in GameFileFinder.required {
            let file = try #require(files[name])
            #expect(file == Self.original(name), "\(name)")
        }
        try checkRealSounds(files)
        let installer = try write(try #require(Self.original("johnnycastaway.exe")), "Setup.exe")
        let importer = AssetImporter(
            installDirectory: at("support/JohnnyCastaway"), pendingDirectory: at("pending"))
        guard case .installed(let assets) = try importer.add([installer]) else {
            Issue.record("not installed"); return
        }
        #expect(SoundPlayer(folder: assets.directory).hasSounds)
    }

    @Test(.enabled(if: original("SCRANTIC.SCR") != nil))
    func realProgram() throws {
        let files = OriginalProgram.gameFiles(in: try #require(Self.original("SCRANTIC.SCR")))
        #expect(files["RESOURCE.MAP"] == nil)
        try checkRealSounds(files)
    }

    private func checkRealSounds(_ files: [String: Data]) throws {
        let expected = Set((0...24).filter { $0 != 11 && $0 != 13 }.map { "sound\($0).wav" })
        #expect(Set(files.keys.filter { $0.hasPrefix("sound") }) == expected)
        for name in expected {
            guard let separate = Self.original(name), let file = files[name] else { continue }
            // The separate files still have the program's padding behind them.
            #expect(separate.prefix(file.count) == file, "\(name)")
        }
    }
}
