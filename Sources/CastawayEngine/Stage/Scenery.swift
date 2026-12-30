import Foundation

public enum Tide: String, Codable, Sendable, CaseIterable { case high, low }

public enum Holiday: String, Codable, Sendable, CaseIterable {
    case halloween, saintPatrick, christmas, newYear

    var sprite: Int {
        switch self {
        case .halloween: return 0
        case .saintPatrick: return 1
        case .christmas: return 2
        case .newYear: return 3
        }
    }

    var place: Point {
        switch self {
        case .halloween: return Point(x: 410, y: 298)
        case .saintPatrick: return Point(x: 333, y: 286)
        case .christmas: return Point(x: 404, y: 267)
        case .newYear: return Point(x: 361, y: 155)
        }
    }

    init?(month: Int, day: Int) {
        switch (month, day) {
        case (10, 29...31): self = .halloween
        case (3, 15...17): self = .saintPatrick
        case (12, 23...25): self = .christmas
        case (12, 29...31), (1, 1): self = .newYear
        default: return nil
        }
    }
}

/// How the island looks for one session.
struct Setting: Equatable, Sendable {
    var isNight = false
    var tide = Tide.high
    /// How far the island is from its standard place.
    var offset = Point.zero
    /// 1 to 5, or nil for no raft.
    var raftStage: Int?
    var holiday: Holiday?
}

/// The island and the sea around it: where everything is, and what's in motion.
struct Scenery {
    static let neededSheets = ["BACKGRND.BMP", "MRAFT.BMP", "HOLIDAY.BMP"]
    static let neededBackdrops = ["OCEAN00.SCR", "OCEAN01.SCR", "OCEAN02.SCR", "NIGHT.SCR", "INTRO.SCR"]

    private enum Picture {
        static let island = 0, lowShore = 1, lowRock = 2
        static let leaves = 12, trunk = 13, shadow = 14
        static let clouds = 15...17
        static let whitecaps = [18, 22, 26]
    }

    static let trunkPlace = Point(x: 442, y: 148)

    private struct Cloud {
        let sprite: Int
        let place: Point
    }

    let setting: Setting
    private let sheet: SpriteSheet
    private let raft: SpriteSheet
    private let decorations: SpriteSheet
    private let sky: Backdrop
    private var clouds: [Cloud] = []
    private let cloudsAreMirrored: Bool
    private var surf: Surf

    init(files: GameFiles, setting: Setting, dice: inout Dice) {
        self.setting = setting
        // `GameFiles` has checked that these are there.
        sheet = files.sprites("BACKGRND.BMP")!
        raft = files.sprites("MRAFT.BMP")!
        decorations = files.sprites("HOLIDAY.BMP")!
        sky = files.backdrop(setting.isNight ? "NIGHT.SCR" : "OCEAN0\(dice.number(in: 0...2)).SCR")!
        cloudsAreMirrored = dice.oneIn(2)
        surf = Surf(dice: Dice(seed: dice.next()))

        // Mostly one. More are rare in recordings of the original.
        let count = dice.pick([1, 2, 3, 4, 5], weight: { [8, 3, 2, 1, 1][$0 - 1] })!
        for _ in 0..<count {
            let sprite = dice.pick(Array(Picture.clouds), weight: { [6, 3, 1][$0 - Picture.clouds.lowerBound] })!
            guard let size = sheet[sprite] else { continue }
            clouds.append(Cloud(sprite: sprite, place: Point(
                x: dice.number(in: -size.width / 2...Canvas.width - size.width / 2),
                y: dice.number(in: 0...max(0, 140 - size.height)))))
        }
    }

    // MARK: What stays put

    /// The parts that don't change during a session.
    ///
    /// - Returns: the picture, and a second one that is 0 only where the open
    ///   sea or the bare sky shows.
    func background() -> (picture: Canvas, cover: Canvas) {
        var picture = Canvas(filledWith: Stage.black)
        picture.show(sky, rest: Stage.black)
        for cloud in clouds {
            picture.draw(sheet, cloud.sprite, at: cloud.place, mirrored: cloudsAreMirrored)
        }
        // Black doesn't count as empty here, so that dark parts cover too.
        var cover = Canvas(filledWith: 0)
        drawIsland(on: &picture)
        drawIsland(on: &cover)
        return (picture, cover)
    }

    private func drawIsland(on canvas: inout Canvas) {
        drawRaft(on: &canvas)
        func put(_ sprite: Int, _ x: Int, _ y: Int) {
            canvas.draw(sheet, sprite, at: Point(x: x, y: y) + setting.offset)
        }
        put(Picture.island, 288, 279)
        if setting.tide == .low {
            put(Picture.lowShore, 249, 303)
            put(Picture.lowRock, 150, 328)
        }
        put(Picture.shadow, 396, 279)
        put(Picture.trunk, Self.trunkPlace.x, Self.trunkPlace.y)
        put(Picture.leaves, 365, 122)
    }

    func drawRaft(on canvas: inout Canvas, onlyWhereZero added: Canvas? = nil) {
        guard let stage = setting.raftStage else { return }
        let place = setting.tide == .high ? Point(x: 512, y: 266) : Point(x: 529, y: 281)
        canvas.draw(raft, min(max(stage, 1), 5) - 1, at: place + setting.offset, onlyWhereZero: added)
    }

    // MARK: What moves

    mutating func moveSurf(time: Timebase) {
        surf.moveOn(time: time)
    }

    func drawSea(on canvas: inout Canvas, cover: Canvas, added: Canvas, time: Timebase) {
        for glint in surf.glints where cover[glint.x, glint.y] == 0 {
            canvas.dot(glint.x, glint.y, color: Stage.white)
        }
        for cap in surf.whitecaps {
            canvas.draw(sheet, Picture.whitecaps[cap.size] + cap.picture(tick: time.tick),
                        at: Point(x: cap.x(tick: time.tick), y: cap.y), onlyWhereZero: cover)
        }
        for (group, wave) in waves.enumerated() {
            // The groups take turns, and one of them moves on every four ticks.
            let turns = time.tick / 4 + 2 - min(group, 2)
            // The wave at the rock is the fourth, and keeps to the left group.
            let step = (group == 3 ? time.tick / 4 + 2 : turns) / 3 % 3
            canvas.draw(sheet, wave.firstSprite + step, at: wave.place + setting.offset, onlyWhereZero: added)
        }
    }

    private var waves: [(firstSprite: Int, place: Point)] {
        switch setting.tide {
        case .high:
            return [(3, Point(x: 270, y: 306)), (6, Point(x: 364, y: 319)), (9, Point(x: 518, y: 303))]
        case .low:
            return [(30, Point(x: 233, y: 323)), (33, Point(x: 367, y: 356)), (36, Point(x: 558, y: 323)),
                    (39, Point(x: 129, y: 340))]
        }
    }

    // MARK: In front

    var trunkStroke: Stroke {
        .sprite(sheet, number: Picture.trunk, at: Self.trunkPlace + setting.offset, mirrored: false, clip: Canvas.area)
    }

    /// Where the trunk is, at the island's standard place.
    var trunkArea: Area {
        let size = sheet[Picture.trunk]
        return Area(x: Self.trunkPlace.x, y: Self.trunkPlace.y, width: size?.width ?? 0, height: size?.height ?? 0)
    }

    func drawDecoration(on canvas: inout Canvas, onlyWhereZero added: Canvas) {
        guard let holiday = setting.holiday else { return }
        canvas.draw(decorations, holiday.sprite, at: holiday.place + setting.offset, onlyWhereZero: added)
    }
}

/// Whitecaps and glints on the open sea.
private struct Surf {
    struct Whitecap {
        static let swell = [0, 1, 2, 3, 2, 1, 0]

        /// 0 is small and far away, 2 is large and near.
        let size: Int
        let y: Int
        let startX: Int
        let born: Int
        let direction: Int
        let ticksPerPicture: Int

        func age(_ tick: Int) -> Int { max(0, tick - born) }
        func isGone(tick: Int) -> Bool { age(tick) / ticksPerPicture >= Self.swell.count }
        func picture(tick: Int) -> Int { Self.swell[min(age(tick) / ticksPerPicture, Self.swell.count - 1)] }
        func x(tick: Int) -> Int { startX + direction * (age(tick) / 10) }
    }

    private static let most = [4, 2, 1]
    private static let rows = [249...289, 289...382, 382...460]

    private(set) var whitecaps: [Whitecap] = []
    private(set) var glints: [Point] = []
    private var dice: Dice
    private let direction: Int

    init(dice: Dice) {
        self.dice = dice
        direction = self.dice.oneIn(2) ? 1 : -1
    }

    mutating func moveOn(time: Timebase) {
        whitecaps.removeAll { $0.isGone(tick: time.tick) }
        for size in Self.rows.indices where whitecaps.filter({ $0.size == size }).count < Self.most[size] {
            guard dice.oneIn(24) else { continue }
            whitecaps.append(Whitecap(
                size: size, y: dice.number(in: Self.rows[size]), startX: dice.number(in: -10...Canvas.width - 10),
                born: time.tick, direction: direction, ticksPerPicture: dice.number(in: 12...20)))
        }
        // Each glint lasts a few updates, so the sea sparkles without buzzing.
        if time.updates % 3 == 0 {
            glints = (0..<dice.number(in: 0...4)).map { _ in
                Point(x: dice.number(in: 0...Canvas.width - 1), y: dice.number(in: 214...249))
            }
        }
    }
}
