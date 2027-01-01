import Foundation

/// A color of the game's palette, 0 to 255 per part.
public struct PaletteColor: Equatable, Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// A set of small pictures. One byte per pixel, 0 is see-through.
struct SpriteSheet: Sendable {
    struct Sprite: Sendable {
        let width: Int
        let height: Int
        let offset: Int
    }

    let sprites: [Sprite]
    let pixels: [UInt8]
    /// Whether these are flames and the like, which light up what's near them.
    var glows = false
    /// Whether these are out at sea or in the sky, behind the palm and whatever stands on the island.
    var isFar = false

    subscript(number: Int) -> Sprite? {
        sprites.indices.contains(number) ? sprites[number] : nil
    }
}

/// A full-screen picture. One byte per pixel.
struct Backdrop: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
}

enum Artwork {
    static let colorCount = 16
    private static let longestSide = 4096
    private static let mostPixels = 8 << 20

    static func palette(from entry: ChunkedEntry) throws -> [PaletteColor] {
        let raw = Array(try entry.container("PAL").bytes("VGA"))
        guard raw.count >= colorCount * 3 else { throw entry.damaged("has too few colors") }
        // Six bits per part. Repeating the top bits makes 63 come out as 255.
        func widen(_ value: UInt8) -> UInt8 {
            let six = value & 0x3F
            return six << 2 | six >> 4
        }
        return (0..<colorCount).map {
            PaletteColor(red: widen(raw[$0 * 3]), green: widen(raw[$0 * 3 + 1]), blue: widen(raw[$0 * 3 + 2]))
        }
    }

    static func spriteSheet(from entry: ChunkedEntry) throws -> SpriteSheet {
        let group = try entry.container("BMP")
        var info = ByteReader(try group.bytes("INF"))
        var sizes: [(width: Int, height: Int)] = []
        do {
            let count = Int(try info.word())
            guard info.remaining >= count * 4 else { throw ByteReader.PastEnd() }
            let widths = try (0..<count).map { _ in Int(try info.word()) }
            sizes = try widths.map { ($0, Int(try info.word())) }
        } catch is ByteReader.PastEnd {
            throw entry.damaged("has an incomplete list of sizes")
        }

        var sprites: [SpriteSheet.Sprite] = []
        var total = 0
        for size in sizes {
            guard size.width <= longestSide, size.height <= longestSide else {
                throw entry.damaged("has an oversized picture")
            }
            sprites.append(.init(width: size.width, height: size.height, offset: total))
            total += size.width * size.height
            guard total <= mostPixels else { throw entry.damaged("has too many pixels") }
        }
        return SpriteSheet(sprites: sprites, pixels: try spread(group.unpacked("BIN"), count: total, entry: entry))
    }

    static func backdrop(from entry: ChunkedEntry) throws -> Backdrop {
        let group = try entry.container("SCR")
        var size = ByteReader(try group.bytes("DIM"))
        guard let width = try? Int(size.word()), let height = try? Int(size.word()),
              (1...longestSide).contains(width), (1...longestSide).contains(height),
              width * height <= mostPixels
        else { throw entry.damaged("has an impossible size") }
        return Backdrop(
            width: width, height: height,
            pixels: try spread(group.unpacked("BIN"), count: width * height, entry: entry))
    }

    /// Two pixels per byte become one, the high half first.
    private static func spread(_ packed: [UInt8], count: Int, entry: ChunkedEntry) throws -> [UInt8] {
        guard packed.count * 2 >= count else { throw entry.damaged("has too few pixels") }
        return [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            packed.withUnsafeBufferPointer { source in
                for index in 0..<count {
                    let pair = source[index / 2]
                    buffer[index] = index % 2 == 0 ? pair >> 4 : pair & 0x0F
                }
            }
            filled = count
        }
    }
}
