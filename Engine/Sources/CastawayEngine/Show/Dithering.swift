import Foundation

/// Finds the checkerboards in a picture. The artists had 16 colors and put two
/// of them on alternating pixels to get a shade in between.
enum Dithering {
    /// For every pixel its own color in the low half and, in the high half, the
    /// color it takes turns with. Both are the same outside of checkerboards.
    static func pairs(in pixels: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard width > 2, height > 2, pixels.count == width * height else {
            return pixels.map { $0 & 0xF | $0 << 4 }
        }
        return [UInt8](unsafeUninitializedCapacity: pixels.count) { pairs, filled in
            pixels.withUnsafeBufferPointer { source in
                let search = Search(source: source, pairs: pairs, width: width, height: height)
                search.findCheckerboards()
                let dots = search.leftoverDots()
                search.findDottedLines(among: dots)
                search.takeInStragglers(among: dots)
            }
            filled = pixels.count
        }
    }

    /// This runs for every picture, so the loops over all pixels do the same
    /// simple steps for each of them, which the compiler turns into fast code.
    private struct Search {
        let source: UnsafeBufferPointer<UInt8>
        let pairs: UnsafeMutableBufferPointer<UInt8>
        let width: Int
        let height: Int

        /// Fills in all pairs. Two by two alternating pixels also occur where a
        /// thin diagonal line crosses a plain area. Two by three don't, so
        /// outlines and lettering stay as they are.
        func findCheckerboards() {
            // 1 where a pixel and those to the right and below alternate, with a
            // border of 0 on all sides to save checks for it.
            let line = width + 2, size = line * (height + 2)
            let corners = [UInt8](unsafeUninitializedCapacity: size) { corners, filled in
                corners.initialize(repeating: 0)
                for y in 0..<(height - 1) {
                    let row = y * width, below = row + width, target = (y + 1) * line + 1
                    for x in 0..<(width - 1) {
                        let isOther: UInt8 = source[row + x] != source[row + x + 1] ? 1 : 0
                        let isFalling: UInt8 = source[row + x] == source[below + x + 1] ? 1 : 0
                        let isRising: UInt8 = source[row + x + 1] == source[below + x] ? 1 : 0
                        corners[target + x] = isOther & isFalling & isRising
                    }
                }
                filled = size
            }
            // Only those that have another one next to them.
            let good = [UInt8](unsafeUninitializedCapacity: size) { good, filled in
                good.initialize(repeating: 0)
                corners.withUnsafeBufferPointer { corners in
                    for index in line..<(size - line) {
                        good[index] = corners[index] & (corners[index - 1] | corners[index + 1]
                            | corners[index - line] | corners[index + line])
                    }
                }
                filled = size
            }
            good.withUnsafeBufferPointer { good in
                for y in 0..<height {
                    let row = y * width, corner = (y + 1) * line + 1
                    for x in 0..<width {
                        let index = row + x, own = source[index] & 0xF
                        // At the ends of a row these are never used.
                        let right = source[min(index + 1, source.count - 1)] & 0xF, left = source[max(index - 1, 0)] & 0xF
                        let isRight = good[corner + x] | good[corner + x - line] != 0
                        let isLeft = good[corner + x - 1] | good[corner + x - 1 - line] != 0
                        pairs[index] = (isRight ? right : isLeft ? left : own) << 4 | own
                    }
                }
            }
        }

        /// Single pixels outside of the checkerboards.
        func leftoverDots() -> [Int] {
            var dots: [Int] = []
            for y in 0..<height {
                for x in 0..<width where !isPaired(y * width + x) && isAlone(y * width + x, x: x) {
                    dots.append(y * width + x)
                }
            }
            return dots
        }

        /// Where a checkerboard is only one pixel high or wide, it's a line of
        /// single dots. The last column of the sea has long ones.
        func findDottedLines(among dots: [Int]) {
            let fewestDots = 4
            for isAcross in [true, false] {
                let step = isAcross ? 1 : width
                for first in dots where !isPaired(first) {
                    let place = isAcross ? first % width : first / width, count = isAcross ? width : height
                    guard place + 2 * (fewestDots - 1) < count else { continue }
                    let own = source[first], other = source[first + step]
                    var length = 0
                    while place + length + 2 < count, source[first + (length + 2) * step] == own,
                          source[first + (length + 1) * step] == other,
                          isAlone(first + (length + 2) * step, x: (first + (length + 2) * step) % width) { length += 2 }
                    guard length >= 2 * (fewestDots - 1) else { continue }
                    for offset in 0...length where !isPaired(first + offset * step) {
                        pairs[first + offset * step] = offset % 2 == 0
                            ? (other & 0xF) << 4 | own & 0xF : (own & 0xF) << 4 | other & 0xF
                    }
                }
            }
        }

        /// At the ragged edge of a checkerboard, single pixels stick out that
        /// continue it but have too few others around them.
        func takeInStragglers(among dots: [Int]) {
            for index in dots where !isPaired(index) {
                let x = index % width, own = source[index] & 0xF
                func join(_ near: Int) -> Bool {
                    guard isPaired(near), pairs[near] >> 4 == own else { return false }
                    pairs[index] = (source[near] & 0xF) << 4 | own
                    return true
                }
                _ = x > 0 && join(index - 1) || x + 1 < width && join(index + 1)
                    || index >= width && join(index - width) || index + width < source.count && join(index + width)
            }
        }

        private func isPaired(_ index: Int) -> Bool { pairs[index] >> 4 != pairs[index] & 0xF }

        /// Whether none of the four pixels next to it has the same color.
        private func isAlone(_ index: Int, x: Int) -> Bool {
            let own = source[index]
            return (x == 0 || source[index - 1] != own) && (x + 1 == width || source[index + 1] != own)
                && (index < width || source[index - width] != own)
                && (index + width >= source.count || source[index + width] != own)
        }
    }
}

extension PaletteColor {
    /// What the eye makes of the two colors side by side. It adds up light, and
    /// the numbers of a color aren't proportional to its light.
    func blended(with other: PaletteColor) -> PaletteColor {
        guard self != other else { return self }
        func light(_ part: UInt8) -> Double {
            let value = Double(part) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func blend(_ one: UInt8, _ two: UInt8) -> UInt8 {
            let sum = (light(one) + light(two)) / 2
            let value = sum <= 0.0031308 ? sum * 12.92 : 1.055 * pow(sum, 1 / 2.4) - 0.055
            return UInt8((min(max(value, 0), 1) * 255).rounded())
        }
        return PaletteColor(
            red: blend(red, other.red), green: blend(green, other.green), blue: blend(blue, other.blue))
    }

    /// The color for each result of `Dithering.pairs`.
    static func blends(of palette: [PaletteColor]) -> [PaletteColor] {
        if palette.count > 16 {
            return stride(from: 0, to: palette.count, by: 16).flatMap { PaletteColor.blends(of: Array(palette[$0..<min($0 + 16, palette.count)])) }
        }
        let black = PaletteColor(red: 0, green: 0, blue: 0)
        let colors = palette.prefix(16) + Array(repeating: black, count: max(0, 16 - palette.count))
        var blends = [PaletteColor](repeating: black, count: 256)
        for one in 0..<16 {
            for two in one..<16 {
                let blend = colors[one].blended(with: colors[two])
                blends[one << 4 | two] = blend
                blends[two << 4 | one] = blend
            }
        }
        return blends
    }
}
