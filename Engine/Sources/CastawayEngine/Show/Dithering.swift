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
                for index in source.indices { pairs[index] = source[index] & 0xF | source[index] << 4 }
                var search = Search(source: source, pairs: pairs, width: width, height: height)
                search.findCheckerboards()
                search.findDottedRows()
                search.takeInStragglers()
            }
            filled = pixels.count
        }
    }

    private struct Search {
        let source: UnsafeBufferPointer<UInt8>
        let pairs: UnsafeMutableBufferPointer<UInt8>
        let width: Int
        let height: Int

        /// Two by two alternating pixels also occur where a thin diagonal line
        /// crosses a plain area. Two by three don't, so outlines and lettering
        /// stay as they are.
        mutating func findCheckerboards() {
            // 1 where a pixel and those to the right and below alternate, with a
            // border of 0 on the left and at the top to save checks for it.
            let line = width + 1
            let corners = [UInt8](unsafeUninitializedCapacity: line * (height + 1)) { corners, filled in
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
                filled = corners.count
            }
            corners.withUnsafeBufferPointer { corners in
                for y in 0..<(height - 1) {
                    for x in 0..<(width - 1) {
                        let corner = (y + 1) * line + x + 1
                        guard corners[corner] != 0,
                              corners[corner - 1] | corners[corner + 1] | corners[corner - line]
                                | corners[corner + line] != 0
                        else { continue }
                        let index = y * width + x
                        let one = source[index] & 0xF, two = source[index + 1] & 0xF
                        pairs[index] = two << 4 | one
                        pairs[index + 1] = one << 4 | two
                        pairs[index + width] = one << 4 | two
                        pairs[index + width + 1] = two << 4 | one
                    }
                }
            }
        }

        /// Where a checkerboard is only one row high, it's a row of single dots.
        mutating func findDottedRows() {
            let fewestDots = 4
            for y in 0..<height {
                var x = 0
                while x + 2 * (fewestDots - 1) < width {
                    let first = y * width + x
                    guard source[first] == source[first + 2], isAlone(x, y), !isPaired(first) else {
                        x += 1
                        continue
                    }
                    let own = source[first] & 0xF, other = source[first + 1] & 0xF
                    var last = x
                    while last + 2 < width, source[y * width + last + 2] & 0xF == own,
                          source[y * width + last + 1] & 0xF == other, isAlone(last + 2, y) { last += 2 }
                    if last - x >= 2 * (fewestDots - 1) {
                        for column in x...last where !isPaired(y * width + column) {
                            pairs[y * width + column] = (column - x) % 2 == 0 ? other << 4 | own : own << 4 | other
                        }
                    }
                    x = last + 1
                }
            }
        }

        /// At the ragged edge of a checkerboard, single pixels stick out that
        /// continue it but have too few others around them.
        mutating func takeInStragglers() {
            for y in 0..<height {
                for x in 0..<width {
                    let index = y * width + x
                    guard !isPaired(index), isAlone(x, y) else { continue }
                    let own = source[index] & 0xF
                    func join(_ near: Int) -> Bool {
                        guard isPaired(near), pairs[near] >> 4 == own else { return false }
                        pairs[index] = (source[near] & 0xF) << 4 | own
                        return true
                    }
                    _ = x > 0 && join(index - 1) || x + 1 < width && join(index + 1)
                        || y > 0 && join(index - width) || y + 1 < height && join(index + width)
                }
            }
        }

        private func isPaired(_ index: Int) -> Bool { pairs[index] >> 4 != pairs[index] & 0xF }

        /// Whether none of the four pixels next to it has the same color.
        private func isAlone(_ x: Int, _ y: Int) -> Bool {
            let index = y * width + x, own = source[index]
            return (x == 0 || source[index - 1] != own) && (x + 1 == width || source[index + 1] != own)
                && (y == 0 || source[index - width] != own) && (y + 1 == height || source[index + width] != own)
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
