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

    #if canImport(CoreGraphics)
    /// The same picture for Core Animation or Core Graphics.
    public func cgImage() -> CGImage? {
        let table = palette.flatMap { [$0.red, $0.green, $0.blue] }
        guard let base = CGColorSpace(name: CGColorSpace.sRGB),
              let space = CGColorSpace(indexedBaseSpace: base, last: palette.count - 1, colorTable: table),
              let provider = CGDataProvider(data: Data(pixels) as CFData)
        else { return nil }
        return CGImage(
            width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: Self.width,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    #endif
}
