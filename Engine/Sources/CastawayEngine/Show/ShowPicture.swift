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
    /// 16 colors. They change with the light, and the pixels stay the same. Near a
    /// fire there are more: 16 for each step from the dark to the light.
    public let palette: [PaletteColor]
    /// For every pixel which of these steps it's in, or nil if all are in the first.
    var steps: [UInt8]?

    init(pixels: [UInt8], palette: [PaletteColor], steps: [UInt8]? = nil) {
        self.pixels = pixels
        self.palette = palette
        self.steps = steps
    }

    /// How many steps there are from the dark to the light of a fire.
    static let lightSteps = 6

    /// Which step each pixel is in. Between two of them the pixels take turns, so
    /// the light has no edges.
    static func steps(around lamps: [(place: Point, reach: Double)]) -> [UInt8] {
        var steps = [UInt8](repeating: 0, count: width * height)
        for lamp in lamps {
            let reach = Int(lamp.reach.rounded(.up))
            let area = Area(x: lamp.place.x - reach, y: lamp.place.y - reach, width: reach * 2, height: reach * 2)
                .intersection(Canvas.area)
            guard !area.isEmpty else { continue }
            for y in area.top..<area.bottom {
                let down = Double(y - lamp.place.y) * 1.3
                for x in area.left..<area.right {
                    let across = Double(x - lamp.place.x)
                    let away = (across * across + down * down).squareRoot() / lamp.reach
                    guard away < 1 else { continue }
                    let strength = min(1, (1 - away) * 1.3) * Double(lightSteps)
                    let step = UInt8(min(Double(lightSteps), strength + Double(Canvas.pattern[(y & 7) << 3 | x & 7]) / 64))
                    let index = y * width + x
                    if step > steps[index] { steps[index] = step }
                }
            }
        }
        return steps
    }

    /// Four bytes per pixel: red, green, blue and 255. With `blendsDithering`,
    /// checkerboards of two colors become the shade in between.
    public func rgba(blendsDithering: Bool = false) -> [UInt8] {
        let colors = blendsDithering ? PaletteColor.blends(of: palette) : palette
        let numbers = blendsDithering ? pairs : pixels
        let mask = blendsDithering ? 0xFF : 0xF
        return [UInt8](unsafeUninitializedCapacity: numbers.count * 4) { buffer, filled in
            for (index, number) in numbers.enumerated() {
                let color = colors[(Int(number) & mask) + Int(steps?[index] ?? 0) * (mask + 1)]
                buffer[index * 4] = color.red
                buffer[index * 4 + 1] = color.green
                buffer[index * 4 + 2] = color.blue
                buffer[index * 4 + 3] = 255
            }
            filled = numbers.count * 4
        }
    }

    private var pairs: [UInt8] { Dithering.pairs(in: pixels, width: Self.width, height: Self.height) }

    /// Compares the memory as a whole. Hosts do this for every picture.
    public static func == (a: ShowPicture, b: ShowPicture) -> Bool {
        guard a.palette == b.palette, a.pixels.count == b.pixels.count, a.steps == b.steps else { return false }
        return a.pixels.withUnsafeBytes { one in
            b.pixels.withUnsafeBytes { two in
                one.baseAddress == two.baseAddress || memcmp(one.baseAddress!, two.baseAddress!, one.count) == 0
            }
        }
    }

    #if canImport(CoreGraphics)
    /// The same picture for Core Animation or Core Graphics.
    ///
    /// In full color, in the layout that Core Animation takes as it is. It
    /// also accepts palette numbers or another color space than the display's,
    /// but converts those itself for every picture, and that takes longer than
    /// all the rest of the show. `colors` are the palette's unless given, and
    /// also say whether to blend the dithering.
    public func cgImage(colors: ScreenColors? = nil) -> CGImage? {
        let colors = colors ?? ScreenColors(palette: palette)
        let byteCount = pixels.count * 4
        guard let data = CFDataCreateMutable(nil, byteCount) else { return nil }
        CFDataSetLength(data, byteCount)
        guard let bytes = CFDataGetMutableBytePtr(data) else { return nil }
        let numbers = colors.blendsDithering ? pairs : pixels
        let mask: UInt8 = colors.blendsDithering ? 0xFF : 0xF
        bytes.withMemoryRebound(to: UInt32.self, capacity: pixels.count) { target in
            colors.table.withUnsafeBufferPointer { table in
                numbers.withUnsafeBufferPointer { source in
                    if let steps {
                        let size = Int(mask) + 1
                        for index in source.indices { target[index] = table[Int(source[index] & mask) + Int(steps[index]) * size] }
                        return
                    }
                    for index in source.indices { target[index] = table[Int(source[index] & mask)] }
                }
            }
        }
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(
            width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: Self.width * 4, space: colors.space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue).union(.byteOrder32Little),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    #endif
}

#if canImport(CoreGraphics)
/// A palette in the color space of a display. Keep it for as long as neither
/// changes.
public struct ScreenColors {
    public let palette: [PaletteColor]
    public let space: CGColorSpace
    /// Whether checkerboards of two colors become the shade in between.
    public let blendsDithering: Bool
    /// 16 pixels, or 256 for the blends, for each step of light: blue, green, red and 255 in memory.
    fileprivate let table: [UInt32]

    /// Without a space that these colors can be put in, they stay in sRGB.
    public init(palette: [PaletteColor], space: CGColorSpace? = nil, blendsDithering: Bool = false) {
        self.palette = palette
        self.blendsDithering = blendsDithering
        let palette = blendsDithering ? PaletteColor.blends(of: palette) : palette
        let plain = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        if let space, space.model == .rgb, let table = Self.table(palette, from: plain, to: space) {
            self.space = space
            self.table = table
        } else {
            self.space = plain
            table = Self.table(palette) { [$0.red, $0.green, $0.blue] }
        }
    }

    private static func table(_ palette: [PaletteColor], _ values: (PaletteColor) -> [UInt8]) -> [UInt32] {
        var table = [UInt32](repeating: UInt32(0xFF00_0000).littleEndian, count: max(16, palette.count))
        for (number, color) in palette.enumerated() {
            let value = values(color)
            let red = UInt32(value[0]) << 16, green = UInt32(value[1]) << 8, blue = UInt32(value[2])
            table[number] = (0xFF00_0000 | red | green | blue).littleEndian
        }
        return table
    }

    private static func table(
        _ palette: [PaletteColor], from plain: CGColorSpace, to space: CGColorSpace
    ) -> [UInt32]? {
        var isComplete = true
        let converted = table(palette) { color in
            let parts: [CGFloat] = [CGFloat(color.red) / 255, CGFloat(color.green) / 255, CGFloat(color.blue) / 255, 1]
            guard let result = CGColor(colorSpace: plain, components: parts)?
                .converted(to: space, intent: .defaultIntent, options: nil)?.components, result.count == 4
            else {
                isComplete = false
                return [0, 0, 0]
            }
            return result.prefix(3).map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
        }
        return isComplete ? converted : nil
    }
}
#endif
