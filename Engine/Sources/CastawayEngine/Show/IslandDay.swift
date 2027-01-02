/// A whole day on an island of our own, for files that come with one: the crab
/// gets up, has things to do, and goes to bed. The day is as long as Johnny's, so
/// each part of it has many sessions. All of a part have the same light, and the
/// next one's comes slowly while the crab goes on.
enum IslandDay {
    struct Part: Sendable {
        let name: String
        /// Which of the three skies. nil is the night's.
        let sky: Int?
        /// What the part begins with.
        var opening: [SceneID] = []
        /// What it does in between, and how many of these there are in a session.
        let pool: [SceneID]
        let count: Int
        /// Those of the pool that come before or after the others.
        var early: Set<SceneID> = []
        var late: Set<SceneID> = []
    }

    /// How a night goes: it's up for a while, goes to bed, and sleeps.
    static let gettingUp = SceneID(file, 44), goingToBed = SceneID(file, 29)
    static let sleeping = ids(40, 41, 42, 43, 51, 52, 53, 54, 55, 56, 57, 58)
    static let sleepsPerSession = 5
    /// Little things to do after every other scene, so the day isn't in a hurry.
    static let quiet = ids(45, 46, 47, 48, 49, 74, 76)
    /// How many other scenes come before one of them is on again.
    static let betweenQuiet = 28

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

    /// What gives light at night. The original has nothing by this name.
    static let fireSheet = "FIRE.BMP"
    /// What is out at sea or in the sky, and the lights there.
    static let farSheet = "FAR.BMP", farFireSheet = "FARFIRE.BMP"
    static let firelight = Light(red: 1, green: 0.94, blue: 0.9)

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
        Scene(file, 40, "Dreams", shift: -272...40, [.night]),
        Scene(file, 41, "Sleeps, and so does the gull", shift: -272...40, [.night]),
        Scene(file, 42, "Sleeps, and is looked at", shift: 0...0, [.night, .touchesWater]),
        Scene(file, 43, "Sleeps while a ship goes by", shift: -272...40, [.night]),
        Scene(file, 44, "Gets up at night", to: .d, shift: -272...40, [.night]),
        Scene(file, 45, "Does nothing much", from: .d, to: .f, shift: -272...40),
        Scene(file, 46, "Draws in the sand", from: .d, to: .d, shift: -272...40),
        Scene(file, 47, "Blows bubbles", from: .d, to: .d, shift: -272...40),
        Scene(file, 48, "Juggles", from: .d, to: .d, shift: -272...40),
        Scene(file, 49, "Meets a snail", from: .d, to: .f, shift: -272...40),
        Scene(file, 50, "Meets a starfish", from: .d, to: .d, shift: -103...40, [.touchesWater]),
        Scene(file, 51, "Sleeps under a leaf", shift: -272...40, [.night]),
        Scene(file, 52, "Sleeps with a light on", shift: -272...40, [.night]),
        Scene(file, 53, "Walks in its sleep", shift: -103...40, [.night, .touchesWater]),
        Scene(file, 54, "Sleeps while dolphins don't", shift: 0...0, [.night, .touchesWater]),
        Scene(file, 55, "Sleeps in a snail's way", shift: -272...40, [.night]),
        Scene(file, 56, "Sleeps under a coconut", shift: -103...40, [.night, .touchesWater]),
        Scene(file, 57, "Sleeps while a whale sings", shift: -152...40, [.night, .touchesWater]),
        Scene(file, 58, "Sleeps and blows bubbles", shift: -272...40, [.night]),
        Scene(file, 59, "Finds a fan", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 60, "Finds a horn", from: .d, to: .d, shift: -103...40, [.touchesWater]),
        Scene(file, 61, "Finds a hat", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 62, "Finds long hair", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 63, "Finds a weight", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 64, "Finds a disc", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 65, "Finds the future", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 66, "Paints the island", from: .d, to: .d, shift: -272...40),
        Scene(file, 67, "Plays a game with a friend", from: .d, to: .d, shift: -272...40),
        Scene(file, 68, "Plays hide and seek", from: .d, to: .d, shift: -272...40),
        Scene(file, 69, "Rides a wave", from: .d, to: .d, shift: -43...40, [.touchesWater]),
        Scene(file, 70, "Fishes up something big", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 71, "Fishes, and the gull has dinner", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 72, "Fishes, and the gull does too", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 73, "Dives with a mask", from: .d, to: .d, shift: -103...40, [.touchesWater]),
        Scene(file, 74, "Lifts weights", from: .d, to: .d, shift: -272...40),
        Scene(file, 75, "Finds somebody in a shell", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 76, "Is copied", from: .d, to: .d, shift: -272...40),
        Scene(file, 77, "Loses its lunch", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 78, "Sees an airplane", from: .d, to: .d, shift: -272...40),
        Scene(file, 79, "Sends smoke signals", from: .d, to: .d, shift: -272...40),
        Scene(file, 80, "Looks at the stars", from: .d, to: .d, shift: -272...40, [.night]),
        Scene(file, 81, "Gets an answer", from: .d, to: .d, shift: 0...0, [.touchesWater]),
        Scene(file, 82, "Builds a big castle for somebody", from: .d, to: .d, shift: -272...40, [.touchesWater]),
        Scene(file, 83, "Gets into a hammock", from: .d, to: .d, shift: -103...40, [.touchesWater]),
    ]
    /// Of these, one in a session is enough.
    static let alike: [Set<SceneID>] = [Set(ids(8, 35, 36)), Set(ids(15, 37, 38)), Set(ids(39, 68)), Set(ids(7, 30, 70, 71, 72)),
        Set(ids(46, 67)), Set(ids(19, 20, 81)), Set(ids(14, 82)), Set(ids(23, 79)), finds]
    /// What the sea brings. This many other scenes come between two of them,
    /// which is about three sessions.
    static let finds = Set(ids(33, 34, 50, 59, 60, 61, 62, 63, 64, 65, 75))
    static let betweenFinds = 20
    static let byID = Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, $0) })

    /// What it may do at any time while it's light.
    private static let anytime = ids(
        4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 24, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 50,
        59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 75, 77, 78, 79, 81, 82, 83)
    static let parts: [Part] = [
        Part(name: "morning", sky: 0, opening: ids(1), pool: ids(2, 3) + anytime, count: 5, early: Set(ids(2, 3))),
        Part(name: "midday", sky: 1, pool: anytime, count: 5),
        Part(name: "afternoon", sky: 1, pool: anytime, count: 5),
        Part(name: "evening", sky: 2, pool: ids(23, 25) + anytime, count: 5, late: Set(ids(25))),
        Part(name: "night", sky: nil, pool: ids(23, 24, 26, 27, 28, 39, 45, 47, 79, 80), count: 1),
    ]

    private static func ids(_ numbers: Int...) -> [SceneID] { numbers.map { SceneID(file, $0) } }

    /// The part that's on now, by the same clock as Johnny's day and night.
    static func part(light: ShowSettings.Light, minuteOfDay: Int) -> Int {
        guard let share = light.shareOfDay(minuteOfDay: minuteOfDay) else { return parts.count - 1 }
        // Until when each part but the night goes.
        return [0.25, 0.52, 0.78].firstIndex { share < $0 } ?? 3
    }
}
