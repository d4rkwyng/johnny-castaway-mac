/// A whole day on an island of our own, for files that come with one: the crab
/// gets up, has things to do, and goes to bed. Each part of the day is a session
/// with its own light, which comes slowly while the crab goes on. Then the next
/// day begins, with other things to do.
enum IslandDay {
    struct Part: Sendable {
        let name: String
        /// Which of the three skies. nil is the night's.
        let sky: Int?
        /// What it always begins and ends with.
        var first: [SceneID] = []
        var last: [SceneID] = []
        /// What it may do in between, in this order, and how many of these.
        let pool: [SceneID]
        let count: Int
    }

    /// How strong red, green and blue are in the light of a part of the day.
    struct Light: Equatable, Sendable {
        var red = 1.0, green = 1.0, blue = 1.0

        func color(_ color: PaletteColor) -> PaletteColor {
            func dim(_ value: UInt8, _ share: Double) -> UInt8 { UInt8((Double(value) * min(max(share, 0), 1)).rounded()) }
            return PaletteColor(red: dim(color.red, red), green: dim(color.green, green), blue: dim(color.blue, blue))
        }

        func toward(_ other: Light, share: Double) -> Light {
            Light(red: red + (other.red - red) * share, green: green + (other.green - green) * share,
                  blue: blue + (other.blue - blue) * share)
        }
    }

    /// The light between two parts of the day, with a sky of its own.
    struct Between: Sendable {
        let sky: String
        let light: Light
    }

    /// How long the light takes from one sky to the next.
    static let lightChange = Timebase.updates(seconds: 13)

    /// What comes between two skies that are far apart. Whoever wants only day has
    /// no night, and goes straight from the evening to the morning.
    static func between(_ old: Setting, _ new: Setting) -> Between? {
        switch (old.isNight, old.sky, new.isNight, new.sky) {
        case (false, 1, false, 2): return Between(sky: "LATE.SCR", light: Light(green: 0.97, blue: 0.90))
        case (false, _, true, _): return Between(sky: "DUSK.SCR", light: Light(red: 0.80, green: 0.74, blue: 0.92))
        case (true, _, false, _): return Between(sky: "DAWN.SCR", light: Light(red: 0.86, green: 0.84, blue: 0.98))
        default: return nil
        }
    }

    static func light(_ setting: Setting) -> Light {
        if setting.isNight { return Light(red: 0.70, green: 0.78, blue: 1) }
        switch setting.sky {
        case 0: return Light(green: 0.97, blue: 0.93)
        case 2: return Light(green: 0.93, blue: 0.85)
        default: return Light()
        }
    }

    static let file = "CRAB"
    static var fileName: String { file + ".ADS" }

    /// Numbered as in `DAY` in Scripts/make-sample.py.
    static let scenes: [Scene] = [
        Scene(file, 1, "Gets up", to: .d, shift: -272...40, []),
        Scene(file, 2, "Washes", from: .e, to: .a, shift: 0...0, [.touchesWater]),
        Scene(file, 3, "Has a coconut for breakfast", from: .d, to: .f, shift: -272...40),
        Scene(file, 4, "Goes for a run", from: .d, to: .e, shift: -272...40),
        Scene(file, 5, "Has a gull on its beach", from: .d, to: .f, shift: -272...40),
        Scene(file, 6, "Follows a butterfly", from: .d, to: .d, shift: -272...40),
        Scene(file, 7, "Fishes up a boot", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 8, "Dives from the palm", from: .e, to: .a, shift: -103...40, [.touchesWater]),
        Scene(file, 9, "Meets a coconut", from: .f, to: .d, shift: -43...40, [.touchesWater]),
        Scene(file, 10, "Sees dolphins", from: .d, to: .f, shift: 0...0, [.touchesWater]),
        Scene(file, 11, "Sees a whale", from: .d, to: .e, shift: -152...40, [.touchesWater]),
        Scene(file, 12, "Has a turtle for a guest", from: .e, to: .a, shift: -92...40, [.touchesWater]),
        Scene(file, 13, "Takes a nap", from: .f, to: .f, shift: -272...40),
        Scene(file, 14, "Builds a castle", from: .f, to: .a, shift: -249...40),
        Scene(file, 15, "Has a visitor", from: .d, to: .a, shift: 0...0, [.touchesWater]),
        Scene(file, 16, "Sees a sail", from: .d, to: .f, shift: -272...40),
        Scene(file, 17, "Sees a gull on a bottle", from: .d, to: .f, shift: 0...0, [.touchesWater]),
        Scene(file, 18, "Follows a bottle", from: .d, to: .f, shift: -272...40, [.touchesWater]),
        Scene(file, 19, "Sends a message", from: .e, to: .f, shift: 0...0, [.touchesWater]),
        Scene(file, 20, "Reads", from: .d, to: .f, shift: -272...40),
        Scene(file, 21, "Meets a cloud", from: .d, to: .f, shift: -272...40),
        Scene(file, 22, "Builds a raft", from: .e, to: .a, shift: 0...0, [.touchesWater]),
        Scene(file, 23, "Cooks", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 24, "Plays the drums", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 25, "Watches the sun go down", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 26, "Sees fireflies", from: .d, to: .d, shift: -272...40, [.night]),
        Scene(file, 27, "Sees shooting stars", from: .d, to: .d, shift: -272...40, [.night]),
        Scene(file, 28, "Dances round the fire", from: .d, to: .d, shift: -272...40, [.night]),
        Scene(file, 29, "Goes to bed", from: .d, shift: -272...40, [.night]),
        Scene(file, 30, "Fishes at the other side", from: .e, to: .e, shift: -272 ... -272, [.drawnLeft, .touchesWater]),
        Scene(file, 31, "Sees a bottle go by", from: .e, to: .e, shift: -272 ... -272, [.drawnLeft, .touchesWater]),
        Scene(file, 32, "Sees a turtle go by", from: .e, to: .e, shift: -272 ... -272, [.drawnLeft, .touchesWater]),
        Scene(file, 33, "Finds a shell", from: .d, to: .d, shift: -103...40, [.touchesWater]),
        Scene(file, 34, "Finds a twig", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 35, "Dives with a roll", from: .e, to: .a, shift: -103...40, [.touchesWater]),
        Scene(file, 36, "Falls flat on the water", from: .e, to: .a, shift: -103...40, [.touchesWater]),
        Scene(file, 37, "Has a visitor, and a flower for her", from: .d, to: .a, shift: 0...0, [.touchesWater]),
        Scene(file, 38, "Has a visitor, and a boot for her", from: .d, to: .a, shift: 0...0, [.touchesWater]),
        Scene(file, 39, "Talks to a friend", from: .d, to: .d, shift: -272...40),
    ]
    /// Of these, one in a session is enough.
    static let alike: [Set<SceneID>] = [Set(ids(8, 35, 36)), Set(ids(15, 37, 38))]
    static let byID = Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, $0) })

    static let parts: [Part] = [
        Part(name: "morning", sky: 0, first: ids(1), pool: ids(33, 2, 3, 4, 5, 6), count: 3),
        Part(name: "midday", sky: 1, last: ids(13), pool: ids(7, 8, 35, 36, 9, 10, 11, 12, 30, 31, 32), count: 3),
        Part(name: "afternoon", sky: 1, pool: ids(34, 14, 39, 15, 37, 38, 16, 17, 18, 19, 20, 21, 22), count: 4),
        Part(name: "evening", sky: 2, pool: ids(10, 16, 23, 24, 25), count: 3),
        Part(name: "night", sky: nil, last: ids(29), pool: ids(26, 27, 28), count: 2),
    ]

    private static func ids(_ numbers: Int...) -> [SceneID] { numbers.map { SceneID(file, $0) } }

    /// The part that comes next. The first goes by the clock, and from there the
    /// day goes on at its own speed. Whoever wants only day or only night, or
    /// night when it's night outside, gets that.
    static func part(after last: Int?, hour: Int, light: ShowSettings.Light, isNight: Bool) -> Int {
        let night = parts.count - 1
        let next: Int
        if let last {
            next = (last + 1) % parts.count
        } else {
            switch hour {
            case 5..<11: next = 0
            case 11..<14: next = 1
            case 14..<18: next = 2
            case 18..<21: next = 3
            default: next = night
            }
        }
        if case .cycle = light { return next }
        if isNight { return night }
        return next == night ? 0 : next
    }
}
