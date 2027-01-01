import Foundation

/// Where the show is drawn: a lasting background and the picture built on it
/// at every update.
struct Stage {
    static let black: UInt8 = 5

    private(set) var picture = Canvas(filledWith: black)
    private var background = Canvas(filledWith: black)
    /// 0 except where scripts have added something to the background. Waves
    /// and the raft stay behind that.
    private var added = Canvas(filledWith: 0)
    private var memory: (background: Canvas, added: Canvas)?
    private(set) var scenery: Scenery?
    /// Our own island as what's far away sees it. See `SpriteSheet.isFar`.
    private var outline: Canvas?
    /// What has been drawn since the background was laid down.
    private(set) var strokes: [Stroke] = []
    /// Where something glows in the picture, and how far that reaches.
    private(set) var lamps: [(place: Point, reach: Double)] = []

    /// Sets up the island for a session.
    mutating func set(_ scenery: Scenery) {
        background = scenery.background()
        added = Canvas(filledWith: 0)
        memory = nil
        outline = nil
        self.scenery = scenery
    }

    /// Another light on the same island. Nothing of what scripts have added stays.
    mutating func replaceBackground(with canvas: Canvas) { background = canvas }

    /// The background on its way from one picture to another. Light comes from the
    /// horizon, and goes there.
    mutating func dissolve(from old: Canvas, to new: Canvas, share: Double, getsDark: Bool) {
        background.mix(old, new, share: share, from: Scenery.horizon, inward: getsDark)
    }

    /// Clears everything, the island and the sea included.
    mutating func clear() {
        background = Canvas(filledWith: Self.black)
        added = Canvas(filledWith: 0)
        memory = nil
        outline = nil
        scenery = nil
    }

    mutating func replaceBackground(with backdrop: Backdrop?) {
        guard let backdrop else { return }
        clear()
        background.show(backdrop, rest: Self.black)
        picture = background
    }

    // MARK: One update

    mutating func layBackground(time: Timebase) {
        strokes.removeAll(keepingCapacity: true)
        lamps.removeAll(keepingCapacity: true)
        picture.copy(Canvas.area, from: background)
        guard let scenery else { return }
        scenery.drawWaves(on: &picture, added: added, time: time)
        scenery.drawRaft(on: &picture, onlyWhereZero: added)
    }

    mutating func draw(_ stroke: Stroke) {
        strokes.append(stroke)
        if case .sprite(let sheet, let number, let place, _, _) = stroke, sheet.glows, let size = sheet[number] {
            lamps.append((Point(x: place.x + size.width / 2, y: place.y + size.height / 2), Double(size.height) * 4))
        }
        if case .sprite(let sheet, let number, let place, let mirrored, let clip) = stroke, sheet.isFar, let scenery {
            if outline == nil { outline = scenery.outline() }
            picture.draw(sheet, number, at: place, mirrored: mirrored, clip: clip, onlyWhereZero: outline)
        } else {
            Self.draw(stroke, on: &picture)
        }
    }

    private static func draw(_ stroke: Stroke, on picture: inout Canvas) {
        switch stroke {
        case .sprite(let sheet, let number, let place, let mirrored, let clip):
            picture.draw(sheet, number, at: place, mirrored: mirrored, clip: clip)
        case .dot(let point, let color, let clip):
            picture.dot(point.x, point.y, color: color, clip: clip)
        case .line(let start, let end, let color, let clip):
            picture.line(from: start, to: end, color: color, clip: clip)
        case .box(let area, let outline, let fill, let clip):
            picture.box(area, outline: outline, fill: fill, clip: clip)
        case .oval(let area, let outline, let fill, let clip):
            picture.oval(area, outline: outline, fill: fill, clip: clip)
        }
    }

    /// Makes what a section has just drawn last, as far as it's in an area.
    ///
    /// Only the strokes themselves are kept. Taking the whole area would
    /// freeze waves and passers-by that happen to be there.
    mutating func keep(_ strokes: [Stroke], in area: Area) {
        let untouched: UInt8 = 0xFF
        let area = area.intersection(Canvas.area)
        guard !area.isEmpty else { return }
        var sheet = Canvas(filledWith: untouched)
        for stroke in strokes { Self.draw(stroke, on: &sheet) }
        for y in area.top..<area.bottom {
            for x in area.left..<area.right where sheet[x, y] != untouched {
                background[x, y] = sheet[x, y]
                added[x, y] = 1
            }
        }
    }

    /// Notes how the background is now, so that part of it can come back.
    mutating func remember(_ area: Area) { memory = (background, added) }

    mutating func putBack(_ area: Area) {
        guard let memory else { return }
        background.copy(area, from: memory.background)
        added.copy(area, from: memory.added)
    }

    /// Covers a share of the picture, from 0 to 1, with black.
    mutating func cover(_ wipe: Wipe, share: Double) {
        for shape in wipe.shapes(share: share) {
            switch shape {
            case .box(let area): picture.box(area, outline: Self.black, fill: Self.black)
            case .oval(let area): picture.oval(area, outline: Self.black, fill: Self.black)
            }
        }
    }

    mutating func drawDecoration() { scenery?.drawDecoration(on: &picture, onlyWhereZero: added) }
}
