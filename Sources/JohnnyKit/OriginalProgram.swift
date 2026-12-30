//
//  Johnny Castaway — takes the game files out of the original programs:
//
//  - SCRANTIC.SCR (or .EXE), the 16-bit Windows program from the disk. It
//    holds the sounds; the two RESOURCE files sit next to it.
//  - "Screen Antics.scr" from the later re-release, with that program and
//    both RESOURCE files packed inside.
//  - The re-release's installer, which holds that .scr packed once more.
//
//  Worked out from those files themselves. Nothing in them is ever run.
//

import Foundation

enum OriginalProgram {

    /// The originals are at most 1.4 MB; this keeps a folder full of other
    /// programs from being read whole.
    static let maxSize = 8 << 20

    static func isProgram(_ name: String) -> Bool {
        ["exe", "scr"].contains((name as NSString).pathExtension.lowercased())
    }

    /// The game files inside `program`, by their proper names: both RESOURCE
    /// files or neither, and any sounds. Empty for every other program.
    static func gameFiles(in program: Data) -> [String: Data] {
        guard program.count <= maxSize else { return [:] }
        let bytes = [UInt8](program)
        guard bytes.starts(with: Array("MZ".utf8)) else { return [:] }
        for candidate in [bytes] + (PackedInstaller.files(in: bytes) ?? []) {
            guard candidate.starts(with: Array("MZ".utf8)) else { continue }
            let image = PackedProgram.unpack(candidate) ?? candidate
            let found = sounds(in: image).merging(pictures(in: image) ?? [:]) { first, _ in first }
            if !found.isEmpty { return found }
        }
        return [:]
    }

    // MARK: - Pictures and scripts

    /// The two RESOURCE files, stored whole. The index says where each entry
    /// begins, and each entry says how long it is; only the real data file
    /// fits all of that.
    private static func pictures(in image: [UInt8]) -> [String: Data]? {
        for hit in positions(of: Array("RESOURCE.001\0".utf8), in: image) {
            let start = hit - 6
            guard start >= 0, let count = image.word(hit + 13), count > 1,
                  start + 21 + count * 8 <= image.count else { continue }
            let offsets = (0..<count).compactMap { image.long(start + 21 + $0 * 8 + 4) }.sorted()
            guard offsets[0] == 0, let volume = volume(with: offsets, in: image) else { continue }
            return ["RESOURCE.MAP": Data(image[start..<(start + 21 + count * 8)]),
                    "RESOURCE.001": Data(image[volume])]
        }
        return nil
    }

    private static func volume(with offsets: [Int], in image: [UInt8]) -> Range<Int>? {
        let entryHeader = 17  // a name in 13 bytes, then the length
        let firstLength = offsets[1] - entryHeader
        guard firstLength >= 0 else { return nil }
        let low = UInt8(firstLength & 0xFF)
        var start = 0
        search: while start + offsets.last! + entryHeader <= image.count {
            defer { start += 1 }
            guard image[start + 13] == low, image.long(start + 13) == firstLength else { continue }
            var end = 0
            for offset in offsets {
                guard offset == end, let length = image.long(start + offset + 13) else { continue search }
                end = offset + entryHeader + length
            }
            if start + end <= image.count { return start..<(start + end) }
        }
        return nil
    }

    // MARK: - Sounds

    /// The sounds are resources of the 16-bit program, called WAVESFX1 to
    /// WAVESFX25. Their order differs between versions, so go by the names.
    private static func sounds(in image: [UInt8]) -> [String: Data] {
        for start in positions(of: Array("MZ".utf8), in: image) {
            guard let header = image.long(start + 0x3C), header < 0x10000,
                  image.word(start + header) == 0x454E else { continue }  // "NE"
            let found = sounds(inProgramAt: start, header: start + header, image)
            if !found.isEmpty { return found }
        }
        return [:]
    }

    private static func sounds(inProgramAt start: Int, header: Int, _ image: [UInt8]) -> [String: Data] {
        guard let tableOffset = image.word(header + 0x24),
              let shift = image.word(header + tableOffset), shift < 16 else { return [:] }
        let nameTableType = 0x800F
        var resources: [(type: Int, id: Int, range: Range<Int>)] = []
        var at = header + tableOffset + 2
        while let type = image.word(at), type != 0, let count = image.word(at + 2) {
            at += 8
            for _ in 0..<count {
                guard let offset = image.word(at), let length = image.word(at + 2),
                      let id = image.word(at + 6) else { return [:] }
                let from = start + offset << shift
                guard from + length << shift <= image.count else { return [:] }
                resources.append((type, id, from..<(from + length << shift)))
                at += 12
            }
        }

        // Rows of: row length, type, number, type name, name.
        var numbers: [Int: Int] = [:]
        for table in resources where table.type == nameTableType {
            var row = table.range.lowerBound
            while let length = image.word(row), length > 6, row + length <= table.range.upperBound,
                  let type = image.word(row + 2), let id = image.word(row + 4) {
                let name = image[(row + 6)..<(row + length)].split(separator: 0).last ?? []
                let text = String(decoding: name, as: UTF8.self)
                if text.hasPrefix("WAVESFX"), let number = Int(text.dropFirst(7)) {
                    numbers[type << 16 | id] = number
                }
                row += length
            }
        }

        var found: [String: Data] = [:]
        for resource in resources {
            guard let number = numbers[resource.type << 16 | resource.id],
                  (1...25).contains(number),
                  let wave = wave(in: image[resource.range]) else { continue }
            // The app's name for the last one, see SoundPlayer.
            found["sound\(SoundPlayer.fileNumber(for: number)).wav"] = wave
        }
        return found
    }

    /// The recording without the padding behind it.
    private static func wave(in bytes: ArraySlice<UInt8>) -> Data? {
        let whole = Array(bytes)
        guard whole.starts(with: Array("RIFF".utf8)), let length = whole.long(4), length + 8 <= whole.count,
              whole.dropFirst(8).starts(with: Array("WAVE".utf8)) else { return nil }
        return Data(whole[..<(length + 8)])
    }

    private static func positions(of pattern: [UInt8], in bytes: [UInt8]) -> [Int] {
        guard let first = pattern.first, bytes.count >= pattern.count else { return [] }
        return (0...(bytes.count - pattern.count)).filter {
            bytes[$0] == first && bytes[$0..<($0 + pattern.count)].elementsEqual(pattern)
        }
    }
}

extension [UInt8] {
    /// Little-endian numbers; nil past the end.
    func word(_ at: Int) -> Int? {
        guard at >= 0, at + 2 <= count else { return nil }
        return Int(self[at]) | Int(self[at + 1]) << 8
    }

    func long(_ at: Int) -> Int? {
        guard let low = word(at), let high = word(at + 2) else { return nil }
        return low | high << 16
    }
}
