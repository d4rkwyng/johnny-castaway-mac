import Foundation

struct Point: Hashable, Sendable {
    var x: Int
    var y: Int

    static func + (a: Point, b: Point) -> Point { Point(x: a.x + b.x, y: a.y + b.y) }
    static let zero = Point(x: 0, y: 0)
}

/// A rectangle of whole pixels. The far edges are not part of it.
struct Area: Equatable, Sendable {
    var left: Int
    var top: Int
    var right: Int
    var bottom: Int

    init(left: Int, top: Int, right: Int, bottom: Int) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    init(x: Int, y: Int, width: Int, height: Int) {
        self.init(left: x, top: y, right: x + width, bottom: y + height)
    }

    var isEmpty: Bool { left >= right || top >= bottom }

    func intersection(_ other: Area) -> Area {
        Area(left: max(left, other.left), top: max(top, other.top),
             right: min(right, other.right), bottom: min(bottom, other.bottom))
    }

    func moved(by offset: Point) -> Area {
        Area(left: left + offset.x, top: top + offset.y, right: right + offset.x, bottom: bottom + offset.y)
    }
}

/// A 640 × 480 picture of palette numbers, and the drawing the scripts need.
struct Canvas: Equatable, Sendable {
    static let width = 640
    static let height = 480
    static let area = Area(x: 0, y: 0, width: width, height: height)

    private(set) var pixels: [UInt8]

    init(filledWith color: UInt8) {
        pixels = [UInt8](repeating: color, count: Self.width * Self.height)
    }

    subscript(x: Int, y: Int) -> UInt8 {
        get { pixels[y * Self.width + x] }
        set { pixels[y * Self.width + x] = newValue }
    }

    // MARK: Pictures

    /// Two pictures at once: the share of dots that are from the second one grows
    /// from 0 to 1, in an even pattern. It begins at one row and spreads up and
    /// down from there, or the other way round. All over at once, blue and yellow
    /// would make a green sky.
    mutating func mix(_ old: Canvas, _ new: Canvas, share: Double, from row: Int, inward: Bool) {
        let lead = 1.2, above = Double(row), below = Double(Self.height - row)
        let reach: [Int] = (0..<Self.height).map { y in
            let away: Double = y < row ? Double(row - y) / above : Double(y - row) / below
            let ahead: Double = share * (1 + lead)
            return Int((ahead - lead * (inward ? 1 - away : away)) * 64)
        }
        pixels.withUnsafeMutableBufferPointer { target in
            old.pixels.withUnsafeBufferPointer { old in
                new.pixels.withUnsafeBufferPointer { new in
                    for y in 0..<Self.height {
                        for x in 0..<Self.width {
                            let index = y * Self.width + x
                            target[index] = Self.pattern[(y & 7) << 3 | x & 7] < reach[y] ? new[index] : old[index]
                        }
                    }
                }
            }
        }
    }

    /// The numbers 0 to 63 in a square, spread so that any first few of them are
    /// evenly apart.
    private static let pattern: [Int] = (0..<64).map { place in
        let x = place & 7, y = place >> 3
        var number = 0
        for bit in 0..<3 {
            let crossed = ((x ^ y) >> bit) & 1, row = (y >> bit) & 1
            number = number * 4 + crossed * 2 + row
        }
        return number
    }

    /// Draws a sprite with its see-through parts left out.
    ///
    /// - Parameter allowed: when given, only pixels where this is 0 are touched.
    mutating func draw(
        _ sheet: SpriteSheet, _ number: Int, at place: Point, mirrored: Bool = false,
        clip: Area = Canvas.area, onlyWhereZero allowed: Canvas? = nil
    ) {
        guard let sprite = sheet[number] else { return }
        let visible = Area(x: place.x, y: place.y, width: sprite.width, height: sprite.height)
            .intersection(clip).intersection(Self.area)
        guard !visible.isEmpty else { return }
        pixels.withUnsafeMutableBufferPointer { target in
            sheet.pixels.withUnsafeBufferPointer { source in
                for y in visible.top..<visible.bottom {
                    let line = sprite.offset + (y - place.y) * sprite.width
                    for x in visible.left..<visible.right {
                        let column = mirrored ? sprite.width - 1 - (x - place.x) : x - place.x
                        let color = source[line + column]
                        if color == 0 { continue }
                        let index = y * Self.width + x
                        if let allowed, allowed.pixels[index] != 0 { continue }
                        target[index] = color
                    }
                }
            }
        }
    }

    /// Fills the picture with a full screen. What a small one leaves over is `rest`.
    mutating func show(_ backdrop: Backdrop, rest: UInt8) {
        self = Canvas(filledWith: rest)
        let columns = min(backdrop.width, Self.width)
        for y in 0..<min(backdrop.height, Self.height) {
            let from = y * backdrop.width, to = y * Self.width
            pixels.replaceSubrange(to..<(to + columns), with: backdrop.pixels[from..<(from + columns)])
        }
    }

    mutating func copy(_ area: Area, from other: Canvas) {
        let area = area.intersection(Self.area)
        guard !area.isEmpty else { return }
        for y in area.top..<area.bottom {
            let row = (y * Self.width + area.left)..<(y * Self.width + area.right)
            pixels.replaceSubrange(row, with: other.pixels[row])
        }
    }

    // MARK: Shapes

    mutating func dot(_ x: Int, _ y: Int, color: UInt8, clip: Area = Canvas.area) {
        guard x >= max(clip.left, 0), x < min(clip.right, Self.width),
              y >= max(clip.top, 0), y < min(clip.bottom, Self.height) else { return }
        self[x, y] = color
    }

    private mutating func span(_ y: Int, _ from: Int, _ to: Int, color: UInt8, clip: Area) {
        let row = Area(left: from, top: y, right: to, bottom: y + 1).intersection(clip).intersection(Self.area)
        guard !row.isEmpty else { return }
        for x in row.left..<row.right { self[x, y] = color }
    }

    /// A line that stops just before its second point.
    mutating func line(from start: Point, to end: Point, color: UInt8, clip: Area = Canvas.area) {
        let across = end.x - start.x, down = end.y - start.y
        let steps = max(abs(across), abs(down))
        guard steps > 0 else { return }
        for step in 0..<steps {
            dot(start.x + Self.rounded(across * step, over: steps),
                start.y + Self.rounded(down * step, over: steps), color: color, clip: clip)
        }
    }

    /// Nearest whole number, halves away from zero.
    private static func rounded(_ value: Int, over divisor: Int) -> Int {
        value >= 0 ? (2 * value + divisor) / (2 * divisor) : -((-2 * value + divisor) / (2 * divisor))
    }

    mutating func box(_ area: Area, outline: UInt8, fill: UInt8, clip: Area = Canvas.area) {
        guard !area.isEmpty else { return }
        for y in Self.rows(area, clip) {
            if y == area.top || y == area.bottom - 1 {
                span(y, area.left, area.right, color: outline, clip: clip)
            } else {
                span(y, area.left + 1, area.right - 1, color: fill, clip: clip)
                span(y, area.left, area.left + 1, color: outline, clip: clip)
                span(y, area.right - 1, area.right, color: outline, clip: clip)
            }
        }
    }

    /// An ellipse that touches all four sides of a box.
    mutating func oval(_ area: Area, outline: UInt8, fill: UInt8, clip: Area = Canvas.area) {
        guard !area.isEmpty else { return }
        let width = area.right - area.left, height = area.bottom - area.top

        /// How many pixels are left out at each end of a row.
        func inset(_ row: Int) -> Int {
            guard row >= 0, row < height else { return width }
            let up = (Double(2 * row + 1) / Double(height)) - 1
            let half = (1 - up * up).squareRoot() * Double(width) / 2
            let edge = Int((Double(width) / 2 - half).rounded())
            return min(edge, (width - 1) / 2)
        }

        for y in Self.rows(area, clip) {
            let row = y - area.top
            let here = inset(row)
            span(y, area.left + here, area.right - here, color: outline, clip: clip)
            // The inside is what has a neighbor on all four sides.
            let inner = max(here + 1, inset(row - 1), inset(row + 1))
            if width - 2 * inner > 0 {
                span(y, area.left + inner, area.right - inner, color: fill, clip: clip)
            }
        }
    }

    private static func rows(_ area: Area, _ clip: Area) -> Range<Int> {
        let seen = area.intersection(clip).intersection(Self.area)
        return seen.top < seen.bottom ? seen.top..<seen.bottom : 0..<0
    }
}
