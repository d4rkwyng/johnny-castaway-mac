import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// What to put on the screen: palette numbers, one byte per pixel, row by row
/// from the top left corner.
public struct ShowPicture: Equatable, Sendable {
    public static let width = Canvas.width
    public static let height = Canvas.height

    public let pixels: [UInt8]
    /// 16 colors. They get darker during a fade, and the pixels stay the same.
    public let palette: [PaletteColor]

    /// Four bytes per pixel: red, green, blue and 255.
    public func rgba() -> [UInt8] {
        [UInt8](unsafeUninitializedCapacity: pixels.count * 4) { buffer, filled in
            for (index, number) in pixels.enumerated() {
                let color = palette[Int(number) & 0xF]
                buffer[index * 4] = color.red
                buffer[index * 4 + 1] = color.green
                buffer[index * 4 + 2] = color.blue
                buffer[index * 4 + 3] = 255
            }
            filled = pixels.count * 4
        }
    }

    /// Compares the memory as a whole. Hosts do this for every picture.
    public static func == (a: ShowPicture, b: ShowPicture) -> Bool {
        guard a.palette == b.palette, a.pixels.count == b.pixels.count else { return false }
        return a.pixels.withUnsafeBytes { one in
            b.pixels.withUnsafeBytes { two in
                one.baseAddress == two.baseAddress || memcmp(one.baseAddress!, two.baseAddress!, one.count) == 0
            }
        }
    }

    #if canImport(CoreGraphics)
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    /// The same picture for Core Animation or Core Graphics.
    ///
    /// In full color, in the layout that Core Animation takes as it is. It
    /// also accepts palette numbers, but converts them itself, and that takes
    /// several times longer than all the rest of the show.
    public func cgImage() -> CGImage? {
        let table = (0..<16).map { number -> UInt32 in
            guard palette.indices.contains(number) else { return 0xFF00_0000 }
            let color = palette[number]
            return 0xFF00_0000 | UInt32(color.red) << 16 | UInt32(color.green) << 8 | UInt32(color.blue)
        }
        let byteCount = pixels.count * 4
        guard let space = Self.colorSpace, let data = CFDataCreateMutable(nil, byteCount) else { return nil }
        CFDataSetLength(data, byteCount)
        guard let bytes = CFDataGetMutableBytePtr(data) else { return nil }
        bytes.withMemoryRebound(to: UInt32.self, capacity: pixels.count) { target in
            table.withUnsafeBufferPointer { colors in
                pixels.withUnsafeBufferPointer { source in
                    for index in source.indices { target[index] = colors[Int(source[index] & 0xF)].littleEndian }
                }
            }
        }
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: Self.width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    #endif
}
