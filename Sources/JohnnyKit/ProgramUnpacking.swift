//
//  Johnny Castaway — the two kinds of packing around the re-released
//  screensaver: an NSIS installer, which is one long LZMA stream, and inside
//  it a program packed with UPX (method NRV2D). Only what those files use.
//

import Foundation

/// Far above the originals, so that damaged sizes can't ask for gigabytes.
private let maxUnpackedSize = 32 << 20

// MARK: - The installer

enum PackedInstaller {

    /// The files in an NSIS installer, or nil when `bytes` isn't one that can
    /// be read.
    static func files(in bytes: [UInt8]) -> [[UInt8]]? {
        // The installer's data begins on a 512-byte boundary: flags, a
        // signature, two sizes, and then the stream.
        let signature: [UInt8] = [0xEF, 0xBE, 0xAD, 0xDE] + Array("NullsoftInst".utf8)
        guard let start = stride(from: 0, to: bytes.count, by: 512).first(where: {
            bytes.dropFirst($0 + 4).starts(with: signature)
        }), let content = LZMADecoder.decode(bytes[min(start + 28, bytes.count)...]) else { return nil }

        // Each block has its length in front. The first is the script.
        var files: [[UInt8]] = []
        var at = 0
        while let length = content.long(at), at + 4 + length <= content.count {
            files.append(Array(content[(at + 4)..<(at + 4 + length)]))
            at += 4 + length
        }
        return Array(files.dropFirst())
    }
}

/// LZMA as described in the public LZMA specification: five bytes of
/// settings, then the packed data up to its end marker.
struct LZMADecoder {

    private struct Damaged: Error {}

    static func decode(_ packed: ArraySlice<UInt8>) -> [UInt8]? {
        guard var decoder = LZMADecoder(Array(packed)) else { return nil }
        do { try decoder.run() } catch { return nil }
        return decoder.out
    }

    /// Where each group of odds starts in `odds`.
    private enum Start {
        static let match = 0
        static let isRepeat = match + 12 << 4
        static let olderThan0 = isRepeat + 12
        static let olderThan1 = olderThan0 + 12
        static let olderThan2 = olderThan1 + 12
        static let longRepeat = olderThan2 + 12
        static let distanceSlot = longRepeat + 12 << 4
        static let distance = distanceSlot + 4 << 6
        static let align = distance + 128
        static let newLength = align + 16
        static let repeatLength = newLength + lengthOdds
        static let literal = repeatLength + lengthOdds
        /// Two choices, then short, middle and long lengths.
        static let lengthOdds = 2 + 16 << 3 + 16 << 3 + 256
    }

    private let input: [UInt8]
    private var next = 0
    private var range: UInt32 = 0xFFFF_FFFF
    private var code: UInt32 = 0
    private(set) var out: [UInt8] = []

    private let literalContextBits: Int
    private let literalPositionMask: Int
    private let positionMask: Int

    private var odds: [UInt16]

    private init?(_ packed: [UInt8]) {
        guard packed.count > 10, packed[0] < 9 * 5 * 5 else { return nil }
        let settings = Int(packed[0])
        literalContextBits = settings % 9
        let literalPositionBits = settings / 9 % 5
        literalPositionMask = (1 << literalPositionBits) - 1
        positionMask = (1 << (settings / 45)) - 1
        odds = [UInt16](
            repeating: 1024, count: Start.literal + 0x300 << (literalContextBits + literalPositionBits))
        input = packed
        next = 6  // the settings, and a byte that is always 0
        for _ in 0..<4 { code = code << 8 | UInt32(packed[next]); next += 1 }
    }

    // MARK: Bits

    private mutating func refill() throws {
        guard range < 1 << 24 else { return }
        guard next < input.count else { throw Damaged() }
        range <<= 8
        code = code << 8 | UInt32(input[next])
        next += 1
    }

    private mutating func bit(_ index: Int) throws -> Int {
        let chance = odds[index]
        let bound = (range >> 11) * UInt32(chance)
        let value: Int
        if code < bound {
            range = bound
            odds[index] = chance + (2048 - chance) >> 5
            value = 0
        } else {
            range -= bound
            code -= bound
            odds[index] = chance - chance >> 5
            value = 1
        }
        try refill()
        return value
    }

    private mutating func evenBits(_ count: Int) throws -> Int {
        var value = 0
        for _ in 0..<count {
            range >>= 1
            let isSet = code >= range
            if isSet { code -= range }
            value = value << 1 | (isSet ? 1 : 0)
            try refill()
        }
        return value
    }

    /// A number of `bits` bits, highest first.
    private mutating func number(at base: Int, bits: Int) throws -> Int {
        var node = 1
        for _ in 0..<bits { node = try node << 1 | bit(base + node) }
        return node - 1 << bits
    }

    /// The same, lowest first.
    private mutating func reversedNumber(at base: Int, bits: Int) throws -> Int {
        var node = 1
        var value = 0
        for index in 0..<bits {
            let one = try bit(base + node)
            node = node << 1 | one
            value |= one << index
        }
        return value
    }

    // MARK: Parts

    private mutating func literal(afterRepeat: Bool, distance: Int) throws {
        let before = Int(out.last ?? 0)
        let context = (out.count & literalPositionMask) << literalContextBits | before >> (8 - literalContextBits)
        let base = Start.literal + 0x300 * context
        var node = 1
        if afterRepeat {
            guard distance < out.count else { throw Damaged() }
            var hint = Int(out[out.count - 1 - distance])
            while node < 0x100 {
                let expected = hint >> 7 & 1
                hint <<= 1
                let one = try bit(base + (1 + expected) << 8 + node)
                node = node << 1 | one
                if one != expected { break }
            }
        }
        while node < 0x100 { node = try node << 1 | bit(base + node) }
        out.append(UInt8(node & 0xFF))
    }

    private mutating func length(at base: Int, _ position: Int) throws -> Int {
        let short = base + 2, middle = short + 16 << 3, long = middle + 16 << 3
        if try bit(base) == 0 { return try 2 + number(at: short + position << 3, bits: 3) }
        if try bit(base + 1) == 0 { return try 10 + number(at: middle + position << 3, bits: 3) }
        return try 18 + number(at: long, bits: 8)
    }

    /// One less than how far back the repeat starts.
    private mutating func distance(length: Int) throws -> Int {
        let slot = try number(at: Start.distanceSlot + min(length - 2, 3) << 6, bits: 6)
        guard slot >= 4 else { return slot }
        let bits = slot >> 1 - 1
        let high = (2 | slot & 1) << bits
        if slot < 14 { return try high + reversedNumber(at: Start.distance + high - slot, bits: bits) }
        let middle = try evenBits(bits - 4) << 4
        return try high + middle + reversedNumber(at: Start.align, bits: 4)
    }

    private mutating func run() throws {
        var state = 0
        var recent = [0, 0, 0, 0]
        while out.count < maxUnpackedSize {
            let position = out.count & positionMask
            if try bit(Start.match + state << 4 + position) == 0 {
                try literal(afterRepeat: state >= 7, distance: recent[0])
                state = state < 4 ? 0 : state < 10 ? state - 3 : state - 6
                continue
            }
            var count: Int
            if try bit(Start.isRepeat + state) == 0 {
                count = try length(at: Start.newLength, position)
                let back = try distance(length: count)
                if back == 0xFFFF_FFFF { return }  // the end marker
                recent = [back, recent[0], recent[1], recent[2]]
                state = state < 7 ? 7 : 10
            } else {
                var isSingle = false
                if try bit(Start.olderThan0 + state) == 0 {
                    isSingle = try bit(Start.longRepeat + state << 4 + position) == 0
                } else if try bit(Start.olderThan1 + state) == 0 {
                    recent.swapAt(0, 1)
                } else if try bit(Start.olderThan2 + state) == 0 {
                    recent = [recent[2], recent[0], recent[1], recent[3]]
                } else {
                    recent = [recent[3], recent[0], recent[1], recent[2]]
                }
                if isSingle {
                    count = 1
                    state = state < 7 ? 9 : 11
                } else {
                    count = try length(at: Start.repeatLength, position)
                    state = state < 7 ? 8 : 11
                }
            }
            guard recent[0] < out.count else { throw Damaged() }
            while count > 0 { out.append(out[out.count - 1 - recent[0]]); count -= 1 }
        }
        throw Damaged()
    }
}

// MARK: - The program

enum PackedProgram {

    /// What a UPX-packed program looks like in memory, or nil when `bytes`
    /// isn't one of the kind used here. Its code may still be scrambled; the
    /// files inside it aren't.
    static func unpack(_ bytes: [UInt8]) -> [UInt8]? {
        let mark = Array("UPX!".utf8)
        guard let header = (0..<min(bytes.count, 4096)).first(where: { bytes[$0...].starts(with: mark) }),
              header + 32 <= bytes.count, bytes[header + 6] == 5,
              let checksum = bytes.long(header + 8),
              let size = bytes.long(header + 16), size <= maxUnpackedSize,
              let packedSize = bytes.long(header + 20), header + 32 + packedSize <= bytes.count
        else { return nil }
        let packed = Array(bytes[(header + 32)..<(header + 32 + packedSize)])
        guard let out = expand(packed, size: size), adler32(out) == checksum else { return nil }
        return out
    }

    private static func expand(_ packed: [UInt8], size: Int) -> [UInt8]? {
        var next = 0
        var bits = 0
        var bitsLeft = 0
        var isPastEnd = false
        func byte() -> Int {
            guard next < packed.count else { isPastEnd = true; return 0 }
            defer { next += 1 }
            return Int(packed[next])
        }
        // Bits come in groups of 32, between the bytes.
        func bit() -> Int {
            if bitsLeft == 0 {
                bits = byte() | byte() << 8 | byte() << 16 | byte() << 24
                bitsLeft = 32
            }
            bitsLeft -= 1
            return bits >> bitsLeft & 1
        }

        var out: [UInt8] = []
        out.reserveCapacity(size)
        var distance = 1
        while !isPastEnd {
            if bit() == 1 {
                guard out.count < size else { return nil }
                out.append(UInt8(byte()))
                continue
            }
            var high = 1
            while !isPastEnd, high < 1 << 26 {
                high = high << 1 | bit()
                if bit() == 1 { break }
                high = (high - 1) << 1 | bit()
            }
            var count: Int
            if high == 2 {  // the same distance again
                count = bit()
            } else {
                let value = (high - 3) << 8 | byte()
                if value == 0xFFFF_FFFF { return out.count == size && !isPastEnd ? out : nil }
                count = 1 - value & 1
                distance = value >> 1 + 1
            }
            count = count << 1 | bit()
            if count == 0 {
                count = 1
                repeat { count = count << 1 | bit() } while !isPastEnd && count < size && bit() == 0
                count += 2
            }
            count += distance > 0x500 ? 2 : 1
            guard distance <= out.count, out.count + count <= size else { return nil }
            for _ in 0..<count { out.append(out[out.count - distance]) }
        }
        return nil
    }

    private static func adler32(_ bytes: [UInt8]) -> Int {
        var a = 1, b = 0
        for byte in bytes {
            a = (a + Int(byte)) % 65521
            b = (b + a) % 65521
        }
        return b << 16 | a
    }
}
