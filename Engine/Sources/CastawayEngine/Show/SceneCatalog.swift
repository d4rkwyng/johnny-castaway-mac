import Foundation

/// One part of one scene script, such as part 2 of `FISHING.ADS`.
public struct SceneID: Hashable, Codable, Sendable, CustomStringConvertible {
    public let file: String
    public let part: Int

    public init(_ file: String, _ part: Int) {
        self.file = file.uppercased()
        self.part = part
    }

    /// From text such as "FISHING 2".
    public init?(_ text: String) {
        let words = text.split(separator: " ")
        guard words.count == 2, let part = Int(words[1]) else { return nil }
        self.init(String(words[0]), part)
    }

    public var description: String { "\(file) \(part)" }
    /// How the castaway gets to the island, for files that have such a scene. The
    /// original's don't, so it only plays when it's asked for.
    public static let arrival = SceneID("ARRIVAL", 1)

    var fileName: String { file + ".ADS" }
}

/// What the planner knows about a scene.
struct Scene: Sendable {
    struct Traits: OptionSet, Sendable {
        let rawValue: Int
        /// Nothing should follow it in the same session.
        static let closes = Traits(rawValue: 1 << 0)
        /// Brings its own full-screen picture. There is no island.
        static let fullScreen = Traits(rawValue: 1 << 1)
        /// Drawn for an island that is 272 pixels further to the left.
        static let drawnLeft = Traits(rawValue: 1 << 2)
        static let night = Traits(rawValue: 1 << 3)
        /// Looks wrong at night.
        static let daylight = Traits(rawValue: 1 << 4)
        /// Draws a raft of its own, so the standing one must go.
        static let ownRaft = Traits(rawValue: 1 << 5)
        /// Needs high tide.
        static let touchesWater = Traits(rawValue: 1 << 6)
        static let rare = Traits(rawValue: 1 << 7)
        /// Part of the story, and never chosen for anything else.
        static let chapter = Traits(rawValue: 1 << 8)
        /// Works on the standing raft, so there has to be one.
        static let needsRaft = Traits(rawValue: 1 << 9)
        /// Something passes in front of the island, and a decoration would be
        /// in front of that.
        static let undecorated = Traits(rawValue: 1 << 10)
        /// The island can be higher or lower, though not further to a side.
        static let anyHeight = Traits(rawValue: 1 << 11)
    }

    static let leftDrawingShift = 272

    let id: SceneID
    let name: String
    /// Where Johnny is at the start, if he's anywhere he can walk to.
    let start: Place?
    /// Where Johnny is at the end, if he can walk on from there.
    let end: Place?
    /// How far the island may be moved sideways.
    let shift: ClosedRange<Int>?
    let traits: Traits

    init(_ file: String, _ part: Int, _ name: String, from start: Place? = nil, to end: Place? = nil,
         shift: ClosedRange<Int>? = nil, _ traits: Traits = []) {
        id = SceneID(file, part)
        self.name = name
        self.start = start
        self.end = end
        self.shift = shift
        self.traits = traits
    }

    func `is`(_ trait: Traits) -> Bool { traits.contains(trait) }

    func suits(_ islandPlace: Point) -> Bool { shift?.contains(islandPlace.x) ?? true }

    /// How far to move everything the scene draws, for an island offset.
    func origin(islandOffset: Point) -> Point {
        if self.is(.fullScreen) { return .zero }
        return islandOffset + Point(x: self.is(.drawnLeft) ? Self.leftDrawingShift : 0, y: 0)
    }
}

enum SceneCatalog {
    static let all: [Scene] = [
        Scene("FISHING", 1, "Fish At A (Junk)", from: .d, to: .d, shift: 0...0),
        Scene("FISHING", 2, "Fish At A Keepers", from: .d, to: .d, shift: -43...40),
        Scene("FISHING", 3, "Eight Arm Menace", from: .d, to: .f, shift: 0...40),
        Scene("FISHING", 4, "Catch 1", from: .e, shift: -272 ... -272, [.closes, .drawnLeft, .touchesWater]),
        Scene("FISHING", 5, "Fish Eats Foul Food", from: .e, shift: -92...40, [.closes, .touchesWater]),
        Scene("FISHING", 6, "Catch 3", from: .d, to: .a, shift: 0...0, [.closes]),
        Scene("FISHING", 7, "Fish At C For Junk", from: .e, to: .e, shift: -272...0, [.drawnLeft]),
        Scene("FISHING", 8, "Fish At Keepers", from: .e, to: .e, shift: -272...0, [.drawnLeft]),
        Scene("MISCGAG", 1, "Hot Summer Days", from: .d, shift: -272...40, [.closes, .daylight]),
        Scene("MISCGAG", 2, "Shark1", from: .d, shift: -152...40, [.closes, .touchesWater]),
        Scene("ACTIVITY", 1, "Gag Dives", from: .e, shift: -103...40, [.closes, .touchesWater]),
        Scene("ACTIVITY", 12, "Gull 3 Still Reading", from: .d, shift: -191...40, [.closes, .daylight]),
        Scene("ACTIVITY", 11, "Gull 2 Bathing", from: .a, shift: 0...0, [.closes, .touchesWater]),
        Scene("ACTIVITY", 10, "Gull 1 Reading", from: .d, to: .f, shift: 0...0, [.daylight]),
        Scene("ACTIVITY", 4, "Mundane Dive", from: .e, to: .e, shift: -152...40, [.touchesWater]),
        Scene("ACTIVITY", 5, "Native 1", from: .e, shift: -272...40, [.closes]),
        Scene("ACTIVITY", 6, "Gag John Read", from: .d, shift: -272...29, [.closes, .daylight]),
        Scene("ACTIVITY", 7, "Mundane John Read", from: .d, to: .f, shift: -272...40, [.daylight]),
        Scene("ACTIVITY", 8, "John Bath", from: .a, to: .d, shift: -211...40, [.touchesWater]),
        Scene("ACTIVITY", 9, "Native 3", from: .e, shift: 0...0, [.closes, .touchesWater]),
        Scene("VISITOR", 1, "Visitor 3", from: .a, to: .a, shift: 0...0, [.touchesWater, .daylight, .rare]),
        Scene("VISITOR", 3, "Visitor 6", from: .b, shift: 0...0, [.closes, .touchesWater, .daylight, .rare, .undecorated]),
        Scene("VISITOR", 4, "Coconut Drop L & R", from: .d, shift: 0...40, [.closes]),
        Scene("VISITOR", 6, "Coconut 360", from: .d, to: .d, shift: -272...40),
        Scene("VISITOR", 7, "Coconut Chase", from: .d, to: .d, shift: -272...40),
        Scene("VISITOR", 5, "Coconut Visitor 5", from: .e, to: .d, shift: -272 ... -272, [.closes, .drawnLeft, .touchesWater, .daylight, .rare]),
        Scene("BUILDING", 1, "Builds a sandcastle", from: .f, to: .a, shift: -249...40),
        Scene("BUILDING", 4, "Liliput 1", from: .a, shift: 0...0, [.closes, .touchesWater, .rare]),
        Scene("BUILDING", 3, "Mundane Sleep", from: .a, to: .c, shift: -272...40),
        Scene("BUILDING", 2, "Liliput 2", from: .f, shift: 0...0, [.closes, .touchesWater, .rare]),
        Scene("BUILDING", 5, "John Builds Fire", from: .d, to: .d, shift: -272...40),
        Scene("BUILDING", 9, "Fire (Night)", from: .d, to: .d, shift: -272...40, [.night]),
        Scene("BUILDING", 7, "Eat", from: .d, to: .d, shift: -272...40),
        Scene("BUILDING", 8, "Eat (Night)", from: .d, to: .d, shift: -272...40, [.night]),
        Scene("BUILDING", 6, "Liliput 3 Night", from: .a, shift: 0...0, [.closes, .night, .touchesWater, .rare]),
        Scene("MARY", 1, "The Date", from: .e, to: .a, shift: 0...0, [.closes, .touchesWater, .chapter, .anyHeight]),
        Scene("MARY", 3, "Johnny Asks For Date", from: .f, shift: 0...0, [.closes, .touchesWater, .daylight, .chapter, .anyHeight]),
        Scene("MARY", 2, "Johnny Glimpses Mary", from: .e, shift: 0...0, [.closes, .touchesWater, .chapter]),
        Scene("MARY", 4, "John & Mary Break Up", from: .e, shift: -130...4, [.closes, .touchesWater, .chapter]),
        Scene("MARY", 5, "Johnny Leaves", shift: -222...0, [.closes, .drawnLeft, .ownRaft, .touchesWater, .chapter]),
        Scene("JOHNNY", 1, "The End", [.closes, .fullScreen, .chapter]),
        Scene("JOHNNY", 2, "John's 1st Message", from: .e, to: .f, shift: 0...0, [.touchesWater, .chapter]),
        Scene("JOHNNY", 3, "John Final Message", from: .e, to: .f, shift: 0...0, [.touchesWater, .chapter]),
        Scene("JOHNNY", 4, "Bottle (Find)", from: .e, to: .f, shift: 0...0, [.touchesWater]),
        Scene("JOHNNY", 5, "Bottle (Throw)", from: .e, to: .f, shift: 0...0, [.touchesWater]),
        Scene("JOHNNY", 6, "John At Work", [.closes, .fullScreen, .chapter]),
        Scene("SUZY", 1, "Suzy City Dweller", [.closes, .fullScreen, .chapter]),
        Scene("SUZY", 2, "John Meets Suzy", [.closes, .fullScreen, .chapter]),
        Scene("WALKSTUF", 1, "Would-be rescuers", from: .a, shift: 0...0, [.closes, .touchesWater, .daylight]),
        Scene("WALKSTUF", 2, "Builds the raft", from: .e, to: .d, shift: -272...40, [.needsRaft, .touchesWater]),
        Scene("WALKSTUF", 3, "Jog", from: .d, to: .e, shift: -272...40),    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    private static let arrival = Scene("ARRIVAL", 1, "A raft in the distance", from: .d, shift: 0...0, [.closes, .touchesWater, .undecorated])

    static func scene(_ id: SceneID) -> Scene? { id == .arrival ? arrival : byID[id] ?? IslandDay.byID[id] }
}
