//
//  Johnny Castaway — remembers how far the story is between launches.
//

import CastawayEngine
import Foundation

public final class StoryKeeper {
    private static let key = "storyProgress"
    /// Versions up to 0.3.0 kept the day and the date under these.
    private static let oldDayKey = "storyCurrentDay"
    private static let oldDateKey = "storyLastDate"

    private static let titleKey = "titleSeen"

    public static let dayCount = 11
    /// Everything that is stored, for starting over completely.
    public static let allKeys = [key, oldDayKey, oldDateKey, titleKey]

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    #if os(macOS)
    // Outside a sandbox this names a file in the user's own Preferences.
    static let sampleSuite = "net.cyduck.JohnnyCastaway.sample-island"
    #else
    static let sampleSuite = "sample-island"
    #endif
    /// The sample island counts its own days, so that the story starts at the
    /// beginning when the game files come.
    public static func forSample() -> StoryKeeper {
        StoryKeeper(defaults: UserDefaults(suiteName: sampleSuite) ?? .standard)
    }

    public var progress: StoryProgress {
        get {
            if let data = defaults.data(forKey: Self.key),
               let saved = try? JSONDecoder().decode(StoryProgress.self, from: data) {
                return saved
            }
            return Self.beginning(ofDay: defaults.integer(forKey: Self.oldDayKey))
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Self.key)
            // The screensaver's defaults save nothing without this.
            defaults.synchronize()
        }
    }

    /// An opening that moves plays in full once, and is short from then on.
    var hasSeenTitle: Bool {
        get { defaults.bool(forKey: Self.titleKey) }
        set { defaults.set(newValue, forKey: Self.titleKey) }
    }

    /// Makes the sample island new again, with its days and its opening.
    public static func forgetSample() { UserDefaults.standard.removePersistentDomain(forName: sampleSuite) }

    public func skipToNextDay() {
        progress = Self.beginning(ofDay: progress.chapter % Self.dayCount + 1)
    }

    public func goBackADay() {
        let day = progress.chapter
        progress = Self.beginning(ofDay: day == 1 ? Self.dayCount : day - 1)
    }

    public func restart() { progress = StoryProgress() }

    /// Progress that stands at the start of a story day, 1 to 11.
    static func beginning(ofDay day: Int) -> StoryProgress {
        // Saved progress is the way to hand the engine a day of our choosing.
        struct Saved: Encodable {
            let chapter: Int
            let isSeen = false
        }
        let saved = Saved(chapter: min(max(day, 1), dayCount))
        return (try? JSONDecoder().decode(StoryProgress.self, from: JSONEncoder().encode(saved)))
            ?? StoryProgress()
    }
}
