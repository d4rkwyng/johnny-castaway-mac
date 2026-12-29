//
//  Johnny Castaway — just enough zip to take the game files out of one:
//  stored and deflated entries, no encryption, no Zip64.
//  GPL-3.0-or-later; see LICENSE.
//

import Compression
import Foundation

struct ZipArchive {

    struct Entry {
        let path: String
        fileprivate let method: Int
        fileprivate let isEncrypted: Bool
        fileprivate let crc: UInt32
        fileprivate let compressedSize: Int
        fileprivate let size: Int
        fileprivate let headerOffset: Int
    }

    struct Unreadable: Error {}

    /// Far above any game or sound file. Sizes come from the zip, so a
    /// damaged one must not be able to ask for gigabytes.
    private static let maxSize = 64 << 20

    let entries: [Entry]
    private let data: Data

    init(_ source: Data) throws {
        data = source.startIndex == 0 ? source : Data(source)
        guard let end = Self.endRecord(in: data) else { throw Unreadable() }
        let count = try Self.int(data, end + 10, 2)
        let directorySize = try Self.int(data, end + 12, 4)
        let directoryOffset = try Self.int(data, end + 16, 4)
        // A self-extracting zip has a program in front that shifts it all.
        let shift = max(end - directorySize - directoryOffset, 0)

        var list: [Entry] = []
        var at = directoryOffset + shift
        for _ in 0..<count {
            guard try Self.int(data, at, 4) == 0x0201_4B50 else { throw Unreadable() }
            let nameLength = try Self.int(data, at + 28, 2)
            let next = try at + 46 + nameLength + Self.int(data, at + 30, 2) + Self.int(data, at + 32, 2)
            guard next <= data.count else { throw Unreadable() }
            list.append(Entry(
                path: String(decoding: data[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self),
                method: try Self.int(data, at + 10, 2),
                isEncrypted: try Self.int(data, at + 8, 2) & 1 != 0,
                crc: UInt32(try Self.int(data, at + 16, 4)),
                compressedSize: try Self.int(data, at + 20, 4),
                size: try Self.int(data, at + 24, 4),
                headerOffset: try Self.int(data, at + 42, 4) + shift))
            at = next
        }
        entries = list
    }

    func contents(of entry: Entry) throws -> Data {
        guard !entry.isEncrypted, entry.size <= Self.maxSize,
              try Self.int(data, entry.headerOffset, 4) == 0x0403_4B50 else { throw Unreadable() }
        let start = try entry.headerOffset + 30
            + Self.int(data, entry.headerOffset + 26, 2) + Self.int(data, entry.headerOffset + 28, 2)
        guard start + entry.compressedSize <= data.count else { throw Unreadable() }
        let packed = data[start..<(start + entry.compressedSize)]

        let result: Data
        switch entry.method {
        case 0: result = Data(packed)
        case 8: result = Self.inflate(packed, size: entry.size)
        default: throw Unreadable()
        }
        guard result.count == entry.size, Self.crc32(result) == entry.crc else { throw Unreadable() }
        return result
    }

    // MARK: - Format details

    /// The record that ends every zip, followed only by a comment.
    private static func endRecord(in data: Data) -> Int? {
        let last = data.count - 22
        guard last >= 0 else { return nil }
        return stride(from: last, through: max(last - 0xFFFF, 0), by: -1).first {
            data[$0] == 0x50 && data[$0 + 1] == 0x4B && data[$0 + 2] == 5 && data[$0 + 3] == 6
        }
    }

    private static func int(_ data: Data, _ offset: Int, _ bytes: Int) throws -> Int {
        guard offset >= 0, offset + bytes <= data.count else { throw Unreadable() }
        return (0..<bytes).reduce(0) { $0 | Int(data[offset + $1]) << (8 * $1) }
    }

    private static func inflate(_ packed: Data, size: Int) -> Data {
        guard size > 0, !packed.isEmpty else { return Data() }
        var out = Data(count: size)
        let written = out.withUnsafeMutableBytes { dst in
            packed.withUnsafeBytes { src in
                compression_decode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, size,
                    src.bindMemory(to: UInt8.self).baseAddress!, packed.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        return out.prefix(written)
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    private static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}
