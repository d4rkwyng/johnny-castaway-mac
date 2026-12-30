import Foundation

/// Where the show is drawn: a lasting background and the picture built on it
/// at every update.
struct Stage {
    static let black: UInt8 = 5
    static let white: UInt8 = 15

    private(set) var picture = Canvas(filledWith: black)
    private var background = Canvas(filledWith: black)
    private var cover = Canvas(filledWith: 1)
    /// 0 except where scripts have added something to the background. Waves
    /// and the raft stay behind that.
    private var added = Canvas(filledWith: 0)
    private var memory: (background: Canvas, added: Canvas)?
    private(set) var scenery: Scenery?
    /// What has been drawn since the background was laid down.
    private(set) var strokes: [Stroke] = []

    /// Sets up the island for a session.
    mutating func set(_ scenery: Scenery) {
        (background, cover) = scenery.background()
        added = Canvas(filledWith: 0)
        memory = nil
        self.scenery = scenery
    }

    /// Clears everything, the island and the sea included.
    mutating func clear() {
        background = Canvas(filledWith: Self.black)
        added = Canvas(filledWith: 0)
        memory = nil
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
        picture.copy(Canvas.area, from: background)
        guard scenery != nil else { return }
        scenery!.moveSurf(time: time)
        scenery!.drawSea(on: &picture, cover: cover, added: added, time: time)
        scenery!.drawRaft(on: &picture, onlyWhereZero: added)
    }

    mutating func draw(_ stroke: Stroke) {
        strokes.append(stroke)
        Self.draw(stroke, on: &picture)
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
                cover[x, y] = 1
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

    /// The decoration is in front of everything on the island, but not of a
    /// ship that passes nearer by.
    mutating func drawDecoration() {
        guard scenery?.setting.holiday != nil else { return }
        scenery?.drawDecoration(on: &picture, onlyWhereZero: added)
        // What's drawn after the ship is in front of the ship as well.
        let ship = strokes.firstIndex { stroke in
            if case .sprite(let sheet, _, _, _, _) = stroke { return sheet.passesInFront }
            return false
        }
        for stroke in strokes[(ship ?? strokes.endIndex)...] { Self.draw(stroke, on: &picture) }
    }
}
