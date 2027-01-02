import Foundation
@testable import CastawayEngine

/// Watches a scene of our own island update by update and notes what looks wrong:
/// things that come from nowhere or are gone at once, things in front of what
/// is nearer, and a crab that isn't there.
struct IslandWatcher {
    struct Fault: Hashable {
        enum Kind: String { case appears, vanishes, wrongOrder = "wrong order", missing }
        let kind: Kind
        /// nil for a fault between two scenes.
        let scene: SceneID?
        let what: String
        /// When the scene began, in updates since the watch did.
        let sceneBegan: Int
        let from: Int
        var until: Int
        let place: Point
        /// Where the foot of the palm is then.
        let palm: Point
        let look: Look

        /// How high it is, if it's a thing.
        var height: Int { what.split(separator: " ").dropFirst(3).first.flatMap { Int($0) } ?? .max }
    }

    /// What to watch, and how the island is then.
    struct Look: Hashable, CustomStringConvertible {
        enum Subject: Hashable {
            case scene(SceneID)
            /// The show as it goes, from an hour of the day on.
            case hour(Int)
        }

        let subject: Subject
        let seed: UInt64
        /// nil leaves it to the show.
        var tide: Tide?
        var holiday: Holiday?

        var description: String {
            let tide = tide.map { ", \($0) tide" } ?? "", hour: String
            if case .hour(let number) = subject { hour = "from \(number):00, " } else { hour = "" }
            return "\(hour)seed \(seed)\(tide), \(holiday?.rawValue ?? "no holiday")"
        }

        var show: (GameFiles) -> Show {
            var settings = ShowSettings()
            settings.showsIntro = false
            settings.wipes = false
            settings.tide = tide
            settings.decoration = holiday.map { .always($0) } ?? .none
            var hour = 12
            switch subject {
            case .scene(let scene):
                settings.forcedScene = scene
                settings.light = IslandDay.byID[scene]?.is(.night) == true ? .alwaysNight : .alwaysDay
            case .hour(let number): hour = number
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let time = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: hour))!
            let seed = seed, clock = Show.Clock(calendar: calendar) { time }, all = settings
            return { Show(files: $0, seed: seed, settings: all, clock: clock) }
        }
    }

    /// Something on screen and what is known of it so far.
    private struct Thing {
        var sprite: Int
        var box: Area
        var order: Int
        /// How many of its dots are opaque, and how many of those nothing covers.
        var size: Int
        var seen = 0
        /// Drawn behind the island, whatever the order.
        var isFar: Bool
        var isCrab: Bool
        var isPalm: Bool
        /// Since when its foot has been at the same height, and where the crab was then.
        var steadySince: Int
        var steadyFoot: Int
        /// Since when it hasn't moved at all.
        var restsSince: Int
        var fromCrab: Int?
        var hasPassedCrab = false

        var middle: Point { Point(x: (box.left + box.right) / 2, y: (box.top + box.bottom) / 2) }
        var foot: Int { box.bottom }
        var name: String { "something \(box.right - box.left) × \(box.bottom - box.top)" }
    }

    /// Fewer dots than this nobody misses.
    private static let fewestDots = 45
    /// How far something may get in one update, in dots.
    private static let nearby = 30
    /// How far the crab gets with its claws, when it picks something up.
    private static let reach = 95.0
    /// How far from its body the crab's arms and claws are, if they are drawn apart.
    private static let arm = 50
    /// How long a wrong order lasts before it counts.
    private static let patience = 6
    /// The top of the sand, at the island's standard place.
    private static let sandTop = 279
    private static let lowInTheWater = 72
    private static let brightRed: UInt8 = 12

    let files: GameFiles
    /// What far things are behind.
    private var outline: (setting: Setting, pixels: [UInt8])?
    private var looks: [String: (size: Int, red: Int, isLimb: Bool)] = [:]

    init(files: GameFiles) { self.files = files }

    /// The standard place and the farthest ones to each side, with both tides, and every holiday.
    static func looks(for scene: SceneID, files: GameFiles) -> [Look] {
        var places: [(seed: UInt64, offset: Point)] = []
        for seed in 1...60 as ClosedRange<UInt64> {
            let show = Look(subject: .scene(scene), seed: seed, tide: .high).show(files)
            show.step()
            if let offset = show.stage.scenery?.setting.offset { places.append((seed, offset)) }
        }
        let usual = places.first { $0.offset == Point(x: 0, y: 20) } ?? places[0]
        let ends = [places.min { $0.offset.x < $1.offset.x }!, places.max { $0.offset.x < $1.offset.x }!,
                    places.min { $0.offset.y < $1.offset.y }!, places.max { $0.offset.y < $1.offset.y }!]
        // Low tide never comes with what goes on in the water.
        let low: Tide = IslandDay.byID[scene]?.is(.touchesWater) == true ? .high : .low
        func look(_ seed: UInt64, _ tide: Tide, _ holiday: Holiday? = nil) -> Look {
            Look(subject: .scene(scene), seed: seed, tide: tide, holiday: holiday)
        }
        var all = [look(usual.seed, .high), look(usual.seed, low)]
        for (index, end) in ends.enumerated() { all.append(look(end.seed, index % 2 == 0 ? .high : low)) }
        all += Holiday.allCases.map { look(usual.seed, .high, $0) }
        var known: Set<Look> = []
        return all.filter { known.insert($0).inserted }
    }

    /// The day itself, for what happens from one scene to the next.
    static let days: [Look] = [9, 10, 12, 13, 14, 15, 16].enumerated().map { index, hour in
        Look(subject: .hour(hour), seed: UInt64(index + 1), holiday: index < 3 ? nil : Holiday.allCases[index - 3])
    }

    // MARK: Watching

    /// - Parameters:
    ///   - longest: how many updates the crab may be out of sight.
    ///   - updates: how long to watch, if it's not a single scene.
    mutating func watch(_ look: Look, missingFor longest: (SceneID?) -> Int, updates: Int) -> [Fault] {
        let show = look.show(files)
        var faults: [Fault] = []
        var open: [String: Fault] = [:]
        var things: [Thing] = []
        var update = 0, lastSeenCrab = 0, sceneBegan = 0, palm = Point.zero, scene: SceneID?
        var setting: Setting?
        var owner = [Int16](repeating: -1, count: Canvas.width * Canvas.height)

        func note(_ kind: Fault.Kind, _ what: String, _ at: Point) {
            faults.append(Fault(kind: kind, scene: show.currentScene, what: what, sceneBegan: sceneBegan, from: update, until: update, place: at, palm: palm, look: look))
        }
        func wrong(_ what: String, _ at: Point) {
            if let fault = open[what], fault.until >= update - 2 {
                open[what]!.until = update
            } else {
                if let fault = open[what], fault.until - fault.from >= Self.patience { faults.append(fault) }
                open[what] = Fault(kind: .wrongOrder, scene: show.currentScene, what: what, sceneBegan: sceneBegan, from: update, until: update, place: at, palm: palm, look: look)
            }
        }

        while true {
            show.step()
            if case .scene(let only) = look.subject {
                guard show.currentScene == only, show.sessionCount == 1, update < 20_000 else { break }
            } else if update >= updates { return faults + open.values.filter { $0.until - $0.from >= Self.patience } }
            if show.currentScene != scene { (scene, sceneBegan) = (show.currentScene, update) }
            let offset = show.stage.scenery?.setting.offset ?? .zero
            palm = Point(x: 462, y: 304) + offset
            // Another island is another picture.
            let isNew = show.stage.scenery?.setting.offset != setting?.offset || show.stage.scenery?.setting.tide != setting?.tide
            setting = show.stage.scenery?.setting
            let before = isNew ? [] : things
            var gone: [Thing] = [], come: [Thing] = []
            things = Self.follow(before, to: present(in: show.stage, owner: &owner, update: update, offset: offset), update: update) {
                if $1 { come.append($0) } else { gone.append($0) }
            }
            let crab = things.filter(\.isCrab).max { $0.seen < $1.seen }
            if !isNew {
                // What the crab picks up or puts down is in one place and then in the other.
                func isMoved(_ thing: Thing, _ others: [Thing]) -> Bool {
                    others.contains { Self.areAlike($0, thing) && hypot(Double($0.middle.x - thing.middle.x), Double($0.middle.y - thing.middle.y)) < Self.reach }
                }
                for thing in gone where !thing.isCrab && isMissed(thing) && !isInTheSea(thing, offset, crab) && !isMoved(thing, come) {
                    note(.vanishes, thing.name, thing.middle)
                }
                for thing in come where !thing.isCrab && isMissed(thing) && !isInTheSea(thing, offset, crab) && !isMoved(thing, gone) {
                    note(.appears, thing.name, thing.middle)
                }
            }

            // It walks behind the palm, sinks into the sand or dives, but it isn't gone at once.
            let crabBefore = before.filter(\.isCrab).max { $0.seen < $1.seen }
            func stands(_ crab: Thing) -> Bool {
                crab.seen >= 300 && crab.box.bottom - crab.box.top >= 30 && crab.foot > palm.y - 20
                    && (palm.x - 190...palm.x + 90).contains(crab.middle.x)
            }
            if let crabBefore, crab == nil, stands(crabBefore) { note(.vanishes, "the crab", crabBefore.middle) }
            if let crab, crabBefore == nil, !isNew, update > sceneBegan + 1, stands(crab) { note(.appears, "the crab", crab.middle) }
            if let crab, crab.seen >= 40 {
                lastSeenCrab = update
            } else if update - lastSeenCrab == longest(show.currentScene) + 1 {
                note(.missing, "the crab", crab?.middle ?? Point(x: 424, y: 330) + offset)
            }
            checkOrder(things, owner: owner, in: show.stage, offset: offset, update: update, wrong: wrong)
            update += 1
        }
        // The next scene has nothing of this one but the crab.
        for thing in things where !thing.isCrab && isMissed(thing) {
            faults.append(Fault(
                kind: .vanishes, scene: show.currentScene, what: thing.name + " at the end", sceneBegan: 0, from: update, until: update,
                place: thing.middle, palm: palm, look: look))
        }
        return faults + open.values.filter { $0.until - $0.from >= Self.patience }
    }

    /// The only big thing with much bright red in it. A ship and a fire have some too.
    private static func isCrab(_ sprite: SpriteSheet.Sprite, red: Int, _ sheet: SpriteSheet) -> Bool {
        red >= 90 && !sheet.glows && (34..<96).contains(sprite.width) && sprite.height < 78
    }

    /// Whether one would see that it's gone. Bubbles and the like may burst.
    private func isMissed(_ thing: Thing) -> Bool {
        let box = thing.box
        let isAtTheEdge = box.left <= 2 || box.right >= Canvas.width - 2 || box.top <= 2 || box.bottom >= Canvas.height - 2
        return !isAtTheEdge && !thing.isPalm && thing.seen >= Self.fewestDots && max(box.right - box.left, box.bottom - box.top) > 12
    }

    /// Whatever is low in the water can come out of it or go down. What the crab
    /// holds isn't in the water, even if there's nothing but water behind it.
    private func isInTheSea(_ thing: Thing, _ offset: Point, _ crab: Thing?) -> Bool {
        if let crab, thing.box.right - thing.box.left <= 65, abs(crab.middle.x - thing.middle.x) < 50, abs(crab.middle.y - thing.middle.y) < 70, crab.foot > thing.foot { return false }
        guard thing.foot > Scenery.horizon, thing.box.bottom - thing.box.top <= Self.lowInTheWater,
              let sheet = files.sprites("BACKGRND.BMP"), let island = sheet[0] else { return false }
        let x = thing.middle.x - offset.x - 288, y = thing.foot - 3 - offset.y - 279
        guard (0..<island.width).contains(x), (0..<island.height).contains(y) else { return true }
        return sheet.pixels[island.offset + y * island.width + x] == 0
    }

    /// The crab's arms and claws are drawn apart from it while it holds something.
    /// A claw is bright red and little else, an arm is a thin dark red line.
    private static func isLimb(_ sprite: SpriteSheet.Sprite, _ counts: [UInt8: Int]) -> Bool {
        let size = counts.values.reduce(0, +), bright = counts[brightRed] ?? 0
        let isClaw = sprite.width < 20 && sprite.height < 20 && bright * 10 > size * 3 && counts.count <= 4
        let isArm = counts[4] != nil && bright == 0 && counts.count == 2 && sprite.width < 46 && sprite.height < 46 && size < 260
        return isClaw || isArm
    }

    /// Everything the scene has drawn, and how much of it can be seen.
    private mutating func present(in stage: Stage, owner: inout [Int16], update: Int, offset: Point) -> [Thing] {
        var things: [Thing] = []
        if outline?.setting != stage.scenery?.setting { outline = stage.scenery.map { ($0.setting, $0.outline().pixels) } }
        let island = outline?.pixels ?? []
        var crabs: [Area] = []
        for case .sprite(let sheet, let number, let place, _, _) in stage.strokes {
            guard let sprite = sheet[number], Self.isCrab(sprite, red: look(of: sprite, in: sheet, Self.key(sheet, number)).red, sheet) else { continue }
            crabs.append(Area(x: place.x, y: place.y, width: sprite.width, height: sprite.height))
        }
        owner.withUnsafeMutableBufferPointer { owner in
            owner.update(repeating: -1)
            for (order, stroke) in stage.strokes.enumerated() {
                guard case .sprite(let sheet, let number, let place, let mirrored, let clip) = stroke, let sprite = sheet[number] else { continue }
                let key = Self.key(sheet, number)
                let look = look(of: sprite, in: sheet, key)
                let box = Area(x: place.x, y: place.y, width: sprite.width, height: sprite.height)
                let isPalm = place == Scenery.trunkPlace + offset || (place == Point(x: 365, y: 122) + offset && sprite.width > 120)
                // Far from the crab, a claw is a fault like anything else.
                if look.isLimb, crabs.contains(where: { Self.gap($0, box) <= Self.arm }) { continue }
                let index = Int16(things.count)
                things.append(Thing(
                    sprite: number, box: box, order: order, size: look.size, isFar: sheet.isFar, isCrab: !isPalm && Self.isCrab(sprite, red: look.red, sheet), isPalm: isPalm,
                    steadySince: update, steadyFoot: box.bottom, restsSince: update))
                Self.eachDot(sheet, sprite, place, mirrored, clip) { x, y, _ in
                    let dot = y * Canvas.width + x
                    if !sheet.isFar || island[dot] == 0 { owner[dot] = index }
                }
            }
            for index in owner where index >= 0 { things[Int(index)].seen += 1 }
        }
        return things
    }

    private static func key(_ sheet: SpriteSheet, _ number: Int) -> String { "\(sheet.glows)\(sheet.sprites.count) \(number)" }

    private mutating func look(of sprite: SpriteSheet.Sprite, in sheet: SpriteSheet, _ key: String) -> (size: Int, red: Int, isLimb: Bool) {
        if let known = looks[key] { return known }
        var counts: [UInt8: Int] = [:]
        for dot in sheet.pixels[sprite.offset..<(sprite.offset + sprite.width * sprite.height)] where dot != 0 { counts[dot, default: 0] += 1 }
        let found = (size: counts.values.reduce(0, +), red: counts[Self.brightRed] ?? 0, isLimb: Self.isLimb(sprite, counts))
        looks[key] = found
        return found
    }

    private static func gap(_ a: Area, _ b: Area) -> Int {
        max(b.left - a.right, a.left - b.right, b.top - a.bottom, a.top - b.bottom)
    }

    private static func eachDot(
        _ sheet: SpriteSheet, _ sprite: SpriteSheet.Sprite, _ place: Point, _ mirrored: Bool, _ clip: Area, _ act: (Int, Int, UInt8) -> Void
    ) {
        let box = Area(x: place.x, y: place.y, width: sprite.width, height: sprite.height).intersection(clip).intersection(Canvas.area)
        guard !box.isEmpty else { return }
        sheet.pixels.withUnsafeBufferPointer { dots in
            for y in box.top..<box.bottom {
                for x in box.left..<box.right {
                    let column = mirrored ? sprite.width - 1 - (x - place.x) : x - place.x
                    let color = dots[sprite.offset + (y - place.y) * sprite.width + column]
                    if color != 0 { act(x, y, color) }
                }
            }
        }
    }

    private static func areAlike(_ a: Thing, _ b: Thing) -> Bool { max(a.size, b.size) <= 4 * min(a.size, b.size) }

    /// Finds out which of the things are the same as before.
    private static func follow(
        _ before: [Thing], to now: [Thing], update: Int, changed: (_ thing: Thing, _ isNew: Bool) -> Void
    ) -> [Thing] {
        var now = now
        var isNew = [Bool](repeating: true, count: now.count)
        for old in before.sorted(by: { $0.seen < $1.seen }) {
            // One thing may become several: a nut breaks, a splash spreads.
            var heir: (index: Int, distance: Double)?
            for index in now.indices where now[index].isPalm == old.isPalm && now[index].isCrab == old.isCrab {
                let new = now[index]
                // A grain of sand doesn't turn into a fish.
                guard gap(old.box, new.box) <= nearby, areAlike(old, new) else { continue }
                isNew[index] = false
                let distance = hypot(Double(old.middle.x - new.middle.x), Double(old.middle.y - new.middle.y)) + (new.sprite == old.sprite ? 0 : 8)
                if distance < heir?.distance ?? .infinity { heir = (index, distance) }
            }
            guard let heir else {
                changed(old, false)
                continue
            }
            if now[heir.index].box == old.box { now[heir.index].restsSince = old.restsSince }
            if abs(now[heir.index].foot - old.steadyFoot) <= 2 {
                now[heir.index].steadySince = old.steadySince
                now[heir.index].steadyFoot = old.steadyFoot
                now[heir.index].fromCrab = old.fromCrab
                now[heir.index].hasPassedCrab = old.hasPassedCrab
            }
        }
        for index in now.indices where isNew[index] { changed(now[index], true) }
        if let crab = now.filter(\.isCrab).max(by: { $0.seen < $1.seen }) {
            for index in now.indices {
                let distance = now[index].middle.x - crab.middle.x
                if let first = now[index].fromCrab {
                    // What it holds keeps its distance.
                    if abs(distance - first) > 24 { now[index].hasPassedCrab = true }
                } else {
                    now[index].fromCrab = distance
                }
            }
        }
        return now
    }

    // MARK: What is in front of what

    private func checkOrder(
        _ things: [Thing], owner: [Int16], in stage: Stage, offset: Point, update: Int, wrong: (String, Point) -> Void
    ) {
        let sand = Self.sandTop + offset.y
        func isSteady(_ thing: Thing) -> Bool { update - thing.steadySince >= 20 }
        /// Something that floats or swims between the horizon and the island.
        func isFarOut(_ thing: Thing) -> Bool {
            isSteady(thing) && !thing.isCrab && !thing.isPalm && thing.hasPassedCrab
                && thing.foot > Scenery.horizon + offset.y && thing.foot < sand && thing.size >= 150
        }
        for thing in things where !thing.isCrab && !thing.isPalm && isSteady(thing) {
            let isFarOut = isFarOut(thing)
            for other in things where other.isCrab || (isFarOut && !thing.isFar && other.isPalm) {
                guard thing.hasPassedCrab, other.isPalm || isSteady(other) else { continue }
                let shouldBeBehind = isFarOut || thing.foot < other.foot - 5
                let shouldBeInFront = !isFarOut && thing.foot > other.foot + 5
                guard (shouldBeBehind && thing.order > other.order) || (shouldBeInFront && thing.order < other.order),
                      shared(stage.strokes[thing.order], stage.strokes[other.order]) >= 12 else { continue }
                wrong("\(thing.name) \(shouldBeBehind ? "in front of" : "behind") \(other.isPalm ? "the palm" : "the crab")", thing.middle)
            }
        }
        // What lies there can be nearer than the crab, but right over it, it looks stuck on.
        for thing in things where !thing.isCrab && !thing.isPalm && thing.hasPassedCrab && update - thing.restsSince >= 60 {
            for crab in things where crab.isCrab && crab.order < thing.order && isSteady(crab) {
                let strokes = (stage.strokes[thing.order], stage.strokes[crab.order])
                if shared(strokes.0, strokes.1) * 3 > min(thing.size, crab.size) { wrong("\(thing.name) lying over the crab", thing.middle) }
            }
        }
        guard let holiday = stage.scenery?.setting.holiday, let sheet = files.sprites("HOLIDAY.BMP"), let sprite = sheet[holiday.sprite] else { return }
        let place = holiday.place + offset
        let foot = place.y + sprite.height
        var decoration: [Int: UInt8] = [:]
        Self.eachDot(sheet, sprite, place, false, Canvas.area) { x, y, color in decoration[y * Canvas.width + x] = color }
        for (index, thing) in things.enumerated() where !thing.isPalm {
            let isBehind = isFarOut(thing)
            let isInFront = thing.isCrab && isSteady(thing) && thing.foot > foot + 3
            guard isBehind || isInFront, case .sprite(let sheet, let number, let place, let mirrored, let clip) = stage.strokes[thing.order],
                  let sprite = sheet[number] else { continue }
            // By what the picture shows, because the decoration is drawn by the engine.
            var showsDecoration = 0, showsThing = 0
            Self.eachDot(sheet, sprite, place, mirrored, clip) { x, y, color in
                let dot = y * Canvas.width + x
                guard owner[dot] == index, let other = decoration[dot], other != color else { return }
                let seen = stage.picture[x, y]
                if seen == other { showsDecoration += 1 } else if seen == color { showsThing += 1 }
            }
            if isBehind, showsThing >= 12 { wrong("\(thing.name) in front of the decoration", thing.middle) }
            if isInFront, showsDecoration >= 12 { wrong("\(thing.name) behind the decoration", thing.middle) }
        }
    }

    /// How many dots two sprites have in common.
    private func shared(_ a: Stroke, _ b: Stroke) -> Int {
        guard case .sprite(let sheetA, let numberA, let placeA, let mirroredA, let clipA) = a,
              case .sprite(let sheetB, let numberB, let placeB, let mirroredB, let clipB) = b,
              let spriteA = sheetA[numberA], let spriteB = sheetB[numberB] else { return 0 }
        let boxB = Area(x: placeB.x, y: placeB.y, width: spriteB.width, height: spriteB.height)
        var count = 0
        Self.eachDot(sheetA, spriteA, placeA, mirroredA, clipA.intersection(clipB).intersection(boxB)) { x, y, _ in
            let column = mirroredB ? spriteB.width - 1 - (x - placeB.x) : x - placeB.x
            if sheetB.pixels[spriteB.offset + (y - placeB.y) * spriteB.width + column] != 0 { count += 1 }
        }
        return count
    }
}
