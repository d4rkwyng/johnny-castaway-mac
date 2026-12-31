import Foundation

/// What the person watching, or a test, can choose. Changes to how things look
/// take effect with the next session.
public struct ShowSettings: Codable, Equatable, Sendable {
    public enum Light: Codable, Equatable, Sendable {
        /// Six hours of day and two of night, over and over from this hour on.
        case cycle(startHour: Int)
        /// Night between two hours of the real day, such as 20 and 6.
        case realNight(fromHour: Int, toHour: Int)
        case alwaysDay
        case alwaysNight

        /// The hour when a new day of the story begins.
        var startOfDay: Int {
            switch self {
            case .cycle(let start): return start
            case .realNight(_, let to): return to
            case .alwaysDay, .alwaysNight: return Self.usualStart
            }
        }

        static let usualStart = 9

        func isNight(minuteOfDay: Int) -> Bool {
            switch self {
            case .alwaysDay: return false
            case .alwaysNight: return true
            case .cycle(let start):
                let sinceStart = ((minuteOfDay - start * 60) % 480 + 480) % 480
                return sinceStart >= 360
            case .realNight(let from, let to):
                let begin = from * 60, end = to * 60
                return begin <= end
                    ? (begin..<end).contains(minuteOfDay)
                    : minuteOfDay >= begin || minuteOfDay < end
            }
        }
    }

    public enum Decoration: Codable, Equatable, Sendable {
        case byCalendar
        case none
        case always(Holiday)
    }

    public var isSoundOn = true
    public var light = Light.cycle(startHour: Light.usualStart)
    /// nil to leave it to chance and to what the scenes need.
    public var tide: Tide?
    public var decoration = Decoration.byCalendar
    public var showsIntro = true
    /// Plays the short form of an opening that moves. The original's doesn't.
    public var isIntroShort = false
    /// Wipe to black between sessions, as the original does, instead of cutting.
    public var wipes = true
    /// Starts a new day of the story with its chapter, instead of leaving to
    /// chance when it comes. For people who only watch for a few minutes.
    public var playsChapterFirst = false

    /// Plays this chapter, 1 to 11, in every session and leaves the saved
    /// progress alone.
    public var forcedChapter: Int?
    /// Plays only this scene, again and again.
    public var forcedScene: SceneID?

    public init() {}
}
