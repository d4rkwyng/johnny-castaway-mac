import Foundation

/// The files an animation script has loaded. All its sections share them.
struct LoadedSprites {
    var bySlot: [Int: SpriteSheet] = [:]
}

/// Something to draw, with everything it needs already looked up. A frame that
/// stays on screen is drawn from the same list again.
enum Stroke {
    case sprite(SpriteSheet, number: Int, at: Point, mirrored: Bool, clip: Area)
    case dot(Point, color: UInt8, clip: Area)
    case line(Point, Point, color: UInt8, clip: Area)
    case box(Area, outline: UInt8, fill: UInt8, clip: Area)
    case oval(Area, outline: UInt8, fill: UInt8, clip: Area)
}

/// One section of an animation script while it runs.
struct SectionPlayer {
    /// The settings that a script can change as it goes.
    private struct Pen {
        var slot = 0
        var outline: UInt8 = 15
        var fill: UInt8 = 15
        var clip = Canvas.area
        var frameTicks = 0
    }

    private enum Remaining {
        case times(Int)
        case until(tick: Int)
    }

    let reel: Reel
    private let firstFrame: Int
    private var frame: Int
    private var isNewFrame = true
    /// The tick from which the present frame's time counts.
    private var countedFrom = 0
    private var pen = Pen()
    private var strokes: [Stroke] = []
    private var remaining: Remaining

    init?(reel: Reel, section: Int, length: Screenplay.Length, tick: Int) {
        guard let start = reel.firstFrame(of: section) else { return nil }
        self.reel = reel
        firstFrame = start
        frame = start
        remaining = Self.remaining(length, tick: tick)
    }

    /// Takes on a new length and carries on from the present frame.
    mutating func extend(_ length: Screenplay.Length, tick: Int) {
        remaining = Self.remaining(length, tick: tick)
    }

    private static func remaining(_ length: Screenplay.Length, tick: Int) -> Remaining {
        switch length {
        case .times(let count): return .times(count)
        case .ticks(let ticks): return .until(tick: tick + ticks)
        }
    }

    /// True while the section shows one frame that repeats without end.
    var isHoldingStill: Bool { reel.holdsStill(at: frame) }

    // MARK: Showing

    /// Draws the present frame. The first time, everything in it happens; after
    /// that it's only drawn again.
    mutating func show(
        on stage: inout Stage, origin: Point, sprites: inout LoadedSprites, files: GameFiles,
        time: Timebase, dice: inout Dice, sounds: inout [Int]
    ) {
        guard isNewFrame else {
            for stroke in strokes { stage.draw(stroke) }
            return
        }
        isNewFrame = false
        strokes.removeAll(keepingCapacity: true)

        // Time counts from the moment the last frame gave way, unless this one
        // sets a new pace. Then it counts from now.
        let paceBefore = pen.frameTicks
        switch reel.frames[frame].pace {
        case .fixed(let ticks): pen.frameTicks = ticks
        case .random(let range): pen.frameTicks = dice.number(in: range)
        case nil: break
        }
        if pen.frameTicks != paceBefore { countedFrom = time.tick }

        for cue in reel.frames[frame].cues {
            switch cue {
            case .chooseSlot(let slot): pen.slot = slot
            case .loadSprites(let name): sprites.bySlot[pen.slot] = files.sprites(name)
            case .emptySlot: sprites.bySlot[pen.slot] = nil
            case .loadBackdrop(let name): stage.replaceBackground(with: files.backdrop(name))
            case .colors(let outline, let fill): (pen.outline, pen.fill) = (outline, fill)
            case .clip(let x1, let y1, let x2, let y2):
                pen.clip = Area(left: x1, top: y1, right: x2 + 1, bottom: y2 + 1).moved(by: origin)
            case .keep(let x, let y, let width, let height):
                stage.keep(strokes, in: Area(x: x, y: y, width: width, height: height).moved(by: origin))
            case .remember(let x, let y, let width, let height):
                stage.remember(Area(x: x, y: y, width: width, height: height).moved(by: origin))
            case .putBack(let x, let y, let width, let height):
                stage.putBack(Area(x: x, y: y, width: width, height: height).moved(by: origin))
            case .sound(let number): sounds.append(number)
            default:
                guard let stroke = stroke(for: cue, origin: origin, sprites: sprites) else { continue }
                strokes.append(stroke)
                stage.draw(stroke)
            }
        }
    }

    private func stroke(for cue: Reel.Cue, origin: Point, sprites: LoadedSprites) -> Stroke? {
        switch cue {
        case .sprite(let x, let y, let number, let slot, let mirrored):
            guard let sheet = sprites.bySlot[slot], sheet[number] != nil else { return nil }
            return .sprite(sheet, number: number, at: Point(x: x, y: y) + origin, mirrored: mirrored, clip: pen.clip)
        case .dot(let x, let y):
            return .dot(Point(x: x, y: y) + origin, color: pen.outline, clip: pen.clip)
        case .line(let x1, let y1, let x2, let y2):
            return .line(Point(x: x1, y: y1) + origin, Point(x: x2, y: y2) + origin, color: pen.outline, clip: pen.clip)
        case .box(let x, let y, let width, let height):
            return .box(Area(x: x, y: y, width: width, height: height).moved(by: origin),
                        outline: pen.outline, fill: pen.fill, clip: pen.clip)
        case .oval(let x, let y, let width, let height):
            return .oval(Area(x: x, y: y, width: width, height: height).moved(by: origin),
                         outline: pen.outline, fill: pen.fill, clip: pen.clip)
        default:
            return nil
        }
    }

    // MARK: Moving on

    enum Outcome {
        case goesOn
        /// Its last frame has been shown for the last time.
        case playedOut
        /// It was only to run for some ticks, and those are over.
        case timeRanOut
    }

    /// Moves to the next frame if this one has been on for long enough.
    mutating func moveOn(time: Timebase) -> Outcome {
        if case .until(let tick) = remaining, time.tick >= tick { return .timeRanOut }
        guard time.isUp(pen.frameTicks, since: countedFrom) else { return .goesOn }
        countedFrom = time.tick
        isNewFrame = true
        switch reel.frames[frame].follow {
        case .nextFrame: frame += 1
        case .jump(let destination): frame = destination
        case .end:
            if case .times(let count) = remaining {
                if count <= 1 { return .playedOut }
                remaining = .times(count - 1)
            }
            frame = firstFrame
            pen = Pen()
        }
        return .goesOn
    }
}
