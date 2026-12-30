//
//  Johnny Castaway — a made-up pair of game files for tests: the right names
//  and layout, one blank picture everywhere and scenes that end at once.
//  Contains no original bytes.
//

import CastawayEngine
import Foundation

struct SyntheticGame {
    var map: [UInt8]
    var data: [UInt8]

    static let backdrops = ["INTRO", "NIGHT", "OCEAN00", "OCEAN01", "OCEAN02"].map { $0 + ".SCR" }
    static let sheets = ["BACKGRND", "HOLIDAY", "JOHNWALK", "MRAFT"].map { $0 + ".BMP" }
    static let scenes = Set(Show.allScenes.map(\.file) + ["STAND"]).sorted().map { $0 + ".ADS" }

    /// A complete set, minus the entries in `omitting`. `marker` ends the data
    /// file, to tell two sets apart. `padding` makes an entry longer, so that
    /// everything after it is somewhere else.
    init(omitting: Set<String> = [], marker: UInt8 = 0, padding: Int = 0) {
        var entries: [(name: String, body: [UInt8])] = []
        entries.append(("JOHNCAST.PAL", Self.group("PAL", [
            Self.piece("VGA", (0..<768).map { UInt8($0 % 64) } + [UInt8](repeating: 0, count: padding)),
        ])))
        for name in Self.backdrops {
            entries.append((name, Self.group("SCR", [
                Self.piece("DIM", Self.words(2, 1)), Self.piece("BIN", Self.packed([0x12])),
            ])))
        }
        for name in Self.sheets {
            entries.append((name, Self.group("BMP", [
                Self.piece("INF", Self.words(1, 2, 1)), Self.piece("BIN", Self.packed([0x34])),
            ])))
        }
        // Section 1: one frame.
        entries.append(("TEST.TTM", [
            Self.piece("PAG", Self.words(1)),
            Self.piece("TT3", Self.packed(Self.words(0x1111, 1, 0x0FF0))),
            Self.group("TTI", [Self.piece("TAG", Self.words(0))]),
        ].flatMap { $0 }))
        // Parts 1 to 16: each plays that section once and ends.
        let script = (1...16).flatMap { part in
            Self.words(part, 0x1330, 1, 1, 0x2005, 1, 1, 1, 0, 0x1510)
                + Self.words(0x1350, 1, 1, 0xF010, 0xFFFF, 0x1510, 0xFFFF)
        }
        for name in Self.scenes {
            entries.append((name, Self.group("ADS", [
                Self.piece("RES", Self.words(1, 1) + Array("TEST.TTM\0".utf8)),
                Self.piece("SCR", Self.packed(script)),
                Self.piece("TAG", Self.words(0)),
            ])))
        }
        entries.removeAll { omitting.contains($0.name) }

        data = []
        var index: [UInt8] = []
        for (name, body) in entries {
            index += Self.long(body.count) + Self.long(data.count)
            data += Array(name.utf8) + [UInt8](repeating: 0, count: 13 - name.utf8.count)
            data += Self.long(body.count) + body
        }
        data.append(marker)
        map = Self.header + Self.words(entries.count) + index
    }

    init(map: [UInt8], data: [UInt8]) {
        self.map = map
        self.data = data
    }

    /// Readable, but with nothing in it.
    static let empty = SyntheticGame(map: header + words(0), data: [0xAA])

    func write(
        to folder: URL, mapName: String = "RESOURCE.MAP", dataName: String = "RESOURCE.001", sounds: [String] = []
    ) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(map).write(to: folder.appendingPathComponent(mapName))
        try Data(data).write(to: folder.appendingPathComponent(dataName))
        for sound in sounds { try Data([1, 2, 3]).write(to: folder.appendingPathComponent(sound)) }
    }

    func gameFiles() throws -> GameFiles { try GameFiles(index: Data(map), volume: Data(data)) }

    // MARK: - Layout

    private static let header = [UInt8](repeating: 0, count: 6) + Array("RESOURCE.001\0".utf8)

    private static func words(_ values: Int...) -> [UInt8] {
        values.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8 & 0xFF)] }
    }
    private static func long(_ value: Int) -> [UInt8] { words(value & 0xFFFF, value >> 16 & 0xFFFF) }

    private static func piece(_ tag: String, _ bytes: [UInt8]) -> [UInt8] {
        Array("\(tag):".utf8) + long(bytes.count) + bytes
    }
    /// A piece made of pieces has the top bit of its size set.
    private static func group(_ tag: String, _ pieces: [[UInt8]]) -> [UInt8] {
        let body = pieces.flatMap { $0 }
        return Array("\(tag):".utf8) + long(body.count | 0x8000_0000) + body
    }
    /// Packed as runs, in literal stretches of up to 127 bytes.
    private static func packed(_ bytes: [UInt8]) -> [UInt8] {
        let runs = stride(from: 0, to: bytes.count, by: 127).flatMap { start -> [UInt8] in
            let stretch = bytes[start..<min(start + 127, bytes.count)]
            return [UInt8(stretch.count)] + stretch
        }
        return [1] + long(bytes.count) + runs
    }
}
