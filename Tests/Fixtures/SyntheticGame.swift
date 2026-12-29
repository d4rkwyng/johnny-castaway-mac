//
//  Johnny Castaway — a made-up resource set for tests: the right names and
//  container format, blank pictures and a script that only yields a frame.
//  Contains no original bytes. GPL-3.0-or-later; see LICENSE.
//

import Foundation

public struct SyntheticGame {
    public var map: [UInt8]
    public var data: [UInt8]

    public static let adsNames = [
        "ACTIVITY", "BUILDING", "FISHING", "JOHNNY", "MARY",
        "MISCGAG", "STAND", "SUZY", "VISITOR", "WALKSTUF",
    ].map { $0 + ".ADS" }

    /// A complete, playable-looking set, minus the resources in `omitting`.
    /// `marker` ends the data file, to tell two sets apart. `ttm` and `ads`
    /// replace the scripts (up to 127 bytes).
    public init(omitting: Set<String> = [], marker: UInt8 = 0,
                ttm: [UInt8] = [0xF0, 0x0F], ads: [UInt8] = [0xFF, 0xFF]) {
        var resources: [(String, [UInt8])] = []
        let version = Self.join(Self.tag("VER:"), Self.u32(5), Array("1.00\0".utf8))
        let noTags = Self.join(Self.tag("TAG:"), Self.u32(2), Self.u16(0))
        resources.append(("TEST.PAL", Self.join(
            Self.tag("PAL:"), Self.u32(0), Self.tag("VGA:"), Self.u32(768),
            [UInt8](repeating: 0, count: 768))))
        for name in ["INTRO", "NIGHT", "OCEAN00", "OCEAN01", "OCEAN02"] {
            resources.append((name + ".SCR", Self.join(
                Self.tag("SCR:"), Self.u16(0), Self.u16(0),
                Self.tag("DIM:"), Self.u32(4), Self.u16(2), Self.u16(1),
                Self.block("BIN:", [0]))))
        }
        for name in ["BACKGRND", "JOHNWALK"] {
            resources.append((name + ".BMP", Self.join(
                Self.tag("BMP:"), Self.u16(2), Self.u16(1),
                Self.tag("INF:"), Self.u32(6), Self.u16(1), Self.u16(2), Self.u16(1),
                Self.block("BIN:", [0]))))
        }
        resources.append(("TEST.TTM", Self.join(
            version, Self.tag("PAG:"), Self.u32(1), [0, 0], Self.block("TT3:", ttm),
            Self.tag("TTI:"), Self.u32(0), noTags)))
        for name in Self.adsNames {
            resources.append((name, Self.join(
                version, Self.tag("ADS:"), Self.u32(0),
                Self.tag("RES:"), Self.u32(0), Self.u16(1), Self.u16(1), Array("TEST.TTM\0".utf8),
                Self.block("SCR:", ads), noTags)))
        }
        resources.removeAll { omitting.contains($0.0) }

        data = []
        var entries: [UInt8] = []
        for (name, body) in resources {
            entries += Self.u32(body.count) + Self.u32(data.count)
            data += Array(name.utf8) + [UInt8](repeating: 0, count: 13 - name.utf8.count)
            data += Self.u32(body.count) + body
        }
        data.append(marker)
        map = [0, 1, 5, 7, 1, 0] + Array("RESOURCE.001\0".utf8) + Self.u16(resources.count) + entries
    }

    /// Parses, but holds no resources at all.
    public static let empty = SyntheticGame(
        map: [0, 1, 5, 7, 1, 0] + Array("RESOURCE.001\0".utf8) + [0, 0], data: [0xAA])

    public init(map: [UInt8], data: [UInt8]) {
        self.map = map
        self.data = data
    }

    public func write(to dir: URL, mapName: String = "RESOURCE.MAP",
                      dataName: String = "RESOURCE.001", sounds: [String] = []) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(map).write(to: dir.appendingPathComponent(mapName))
        try Data(data).write(to: dir.appendingPathComponent(dataName))
        for sound in sounds { try Data([1, 2, 3]).write(to: dir.appendingPathComponent(sound)) }
    }

    private static func join(_ parts: [UInt8]...) -> [UInt8] { Array(parts.joined()) }
    private static func tag(_ s: String) -> [UInt8] { Array(s.utf8) }
    private static func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)] }
    private static func u32(_ v: Int) -> [UInt8] { u16(v & 0xFFFF) + u16(v >> 16) }
    /// A compressed block using RLE literals.
    private static func block(_ name: String, _ bytes: [UInt8]) -> [UInt8] {
        join(tag(name), u32(bytes.count + 1 + 5), [1], u32(bytes.count), [UInt8(bytes.count)], bytes)
    }
}
