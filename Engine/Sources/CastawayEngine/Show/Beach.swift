/// What the sea leaves on the beach of our own island, and takes away again:
/// shells, a starfish, a stick. It has nothing to do with the scenes, and goes
/// on behind them.
struct Beach {
    static let sheet = "SHORE.BMP"
    /// The first pictures are of the water round something that floats.
    private static let ripples = 2

    /// Where things lie, by the middle of their lower edge, on the island at its
    /// standard place. Low tide bares more sand, in front of the rest. The crab's
    /// bed is between the second and the third.
    private static let highPlaces = [(340, 331), (370, 332), (478, 341), (510, 339), (541, 335), (568, 329)]
        .map { Point(x: $0.0, y: $0.1) }
    private static let lowPlaces = [(292, 346), (330, 351), (398, 359), (446, 362), (496, 361), (548, 357), (594, 345)]
        .map { Point(x: $0.0, y: $0.1) }

    private struct Thing {
        let sprite: Int
        let place: Point
        /// Which way it comes from, or goes.
        let side: Int
        var journey: Journey?
    }

    private struct Journey {
        let isArrival: Bool
        let began: Int
    }

    /// How long it takes from the sea to the sand.
    private static let journeyUpdates = Timebase.updates(seconds: 13)
    /// How far out it comes up from the water.
    private static let farOut = 46, farAside = 64

    /// Nothing lies nearer to another thing than this.
    private static let apart = 46

    private var dice: Dice
    private var setting: Setting?
    private var things: [Thing] = []
    private var nextChange = 0

    init(seed: UInt64) { dice = Dice(seed: seed) }

    /// How many lie there or are on their way.
    var count: Int { things.count }

    /// Another island has other things on it. The same one keeps what it has.
    mutating func set(_ setting: Setting, keeps: Bool, sprites: Int, now: Int) {
        self.setting = setting
        guard !keeps else { return }
        things = []
        for _ in 0..<dice.number(in: setting.tide == .low ? 1...2 : 0...1) { add(sprites: sprites, journey: nil) }
        nextChange = now + pause()
    }

    mutating func clear() {
        setting = nil
        things = []
    }

    private mutating func pause() -> Int { Timebase.updates(seconds: Double(dice.number(in: 150...330))) }

    private var places: [Point] { setting?.tide == .low ? Self.highPlaces + Self.lowPlaces : Self.highPlaces }

    private mutating func add(sprites: Int, journey: Journey?) {
        let free = places.filter { place in
            !things.contains { abs($0.place.x - place.x) < Self.apart && abs($0.place.y - place.y) < Self.apart / 2 }
        }
        // Two of a kind next to each other would look like a mistake.
        let fresh = Array(Self.ripples..<max(Self.ripples, sprites)).filter { sprite in !things.contains { $0.sprite == sprite } }
        guard let place = dice.pick(free), let sprite = dice.pick(fresh) else { return }
        things.append(Thing(sprite: sprite, place: place, side: dice.oneIn(2) ? 1 : -1, journey: journey))
    }

    private mutating func moveOn(now: Int, sprites: Int) {
        things.removeAll { $0.journey.map { !$0.isArrival && now >= $0.began + Self.journeyUpdates } ?? false }
        for index in things.indices {
            if let journey = things[index].journey, journey.isArrival, now >= journey.began + Self.journeyUpdates {
                things[index].journey = nil
            }
        }
        guard now >= nextChange else { return }
        nextChange = now + pause()
        // One is a find. More would be litter.
        let most = setting?.tide == .low ? 2 : 1
        if things.isEmpty || (things.count < most && dice.oneIn(2)) {
            add(sprites: sprites, journey: Journey(isArrival: true, began: now))
        } else if let index = dice.pick(Array(things.indices.filter { things[$0].journey == nil })) {
            things[index].journey = Journey(isArrival: false, began: now)
        }
    }

    mutating func draw(on canvas: inout Canvas, added: Canvas, sheet: SpriteSheet, now: Int) {
        guard let setting else { return }
        moveOn(now: now, sprites: sheet.sprites.count)
        for thing in things.sorted(by: { $0.place.y < $1.place.y }) {
            guard let size = sheet[thing.sprite] else { continue }
            var foot = thing.place + setting.offset
            var hidden = 0
            if let journey = thing.journey {
                let along = min(max(Double(now - journey.began) / Double(Self.journeyUpdates), 0), 1)
                let way = journey.isArrival ? 1 - along : along
                foot.x += Int((way * Double(Self.farAside * thing.side)).rounded())
                foot.y += Int((way * Double(Self.farOut)).rounded())
                // On the sand it's all there, in the water the lower part isn't,
                // and far out it comes up or goes down.
                let out = way * Double(Self.farOut) - 5
                let afloat = min(max(out / 6, 0), 1), under = min(max((way - 0.88) / 0.12, 0), 1)
                let share = afloat * (0.35 + 0.65 * under)
                hidden = Int((Double(size.height) * share).rounded(.up))
                let bob = afloat > 0 && now / 9 % 2 == 0 ? 1 : 0
                foot.y += bob
                if afloat == 1, hidden < size.height {
                    let ripple = now / 9 % Self.ripples
                    let width = sheet[ripple]?.width ?? 0
                    let height = sheet[ripple]?.height ?? 0
                    canvas.draw(sheet, ripple, at: Point(x: foot.x - width / 2, y: foot.y - height + 1), onlyWhereZero: added)
                }
            }
            canvas.draw(
                sheet, thing.sprite, at: Point(x: foot.x - size.width / 2, y: foot.y - size.height + hidden),
                clip: Area(left: 0, top: 0, right: Canvas.width, bottom: foot.y), onlyWhereZero: added)
        }
    }
}
