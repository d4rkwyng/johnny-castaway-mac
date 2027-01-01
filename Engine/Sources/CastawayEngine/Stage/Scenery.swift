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
    /// Which of the three skies, or nil to leave it to chance.
    var sky: Int?
}

/// The island and the sea around it: where everything is, and what's in motion.
struct Scenery {
    static let neededSheets = ["BACKGRND.BMP", "MRAFT.BMP", "HOLIDAY.BMP"]
    static let neededBackdrops = ["OCEAN00.SCR", "OCEAN01.SCR", "OCEAN02.SCR", "NIGHT.SCR", "INTRO.SCR"]

    private enum Picture {
        static let island = 0, lowShore = 1, lowRock = 2
        static let leaves = 12, trunk = 13, shadow = 14
        static let clouds = 15...17
    }

    static let horizon = 190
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

    /// - Parameter before: what was there until now, if the clouds should stay.
    init(files: GameFiles, setting: Setting, after before: Scenery? = nil, dice: inout Dice) {
        self.setting = setting
        // `GameFiles` has checked that these are there.
        sheet = files.sprites("BACKGRND.BMP")!
        raft = files.sprites("MRAFT.BMP")!
        decorations = files.sprites("HOLIDAY.BMP")!
        var setting = setting
        if !setting.isNight, setting.sky == nil { setting.sky = dice.number(in: 0...2) }
        sky = files.backdrop(Self.backdropName(setting))!
        if let before {
            clouds = before.clouds
            cloudsAreMirrored = before.cloudsAreMirrored
            return
        }
        cloudsAreMirrored = dice.oneIn(2)

        // As in 53 sessions of the original: mostly one, of any size, and always
        // whole.
        let count = dice.pick([0, 1, 2, 3, 4], weight: { [4, 12, 3, 2, 1][$0] })!
        for _ in 0..<count {
            guard let sprite = dice.pick(Array(Picture.clouds)), let size = sheet[sprite] else { continue }
            clouds.append(Cloud(sprite: sprite, place: Point(
                x: dice.number(in: 0...max(0, Canvas.width - size.width)),
                y: dice.number(in: 0...max(0, 140 - size.height)))))
        }
    }

    static func backdropName(_ setting: Setting) -> String {
        setting.isNight ? "NIGHT.SCR" : "OCEAN0\(setting.sky ?? 0).SCR"
    }

    // MARK: What stays put

    /// The parts that don't change during a session, perhaps under another sky.
    func background(under other: Backdrop? = nil) -> Canvas {
        var picture = Canvas(filledWith: Stage.black)
        picture.show(other ?? sky, rest: Stage.black)
        for cloud in clouds {
            picture.draw(sheet, cloud.sprite, at: cloud.place, mirrored: cloudsAreMirrored)
        }
        drawIsland(on: &picture)
        return picture
    }

    /// The island and what stands on it, and 0 where one can look past it.
    func outline() -> Canvas {
        var picture = Canvas(filledWith: 0)
        drawIsland(on: &picture)
        drawDecoration(on: &picture, onlyWhereZero: Canvas(filledWith: 0))
        return picture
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

    /// The waves around the island. The open sea stays still, as in the original.
    func drawWaves(on canvas: inout Canvas, added: Canvas, time: Timebase) {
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
