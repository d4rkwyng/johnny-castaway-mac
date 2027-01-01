import Foundation

/// How far the story is. Save it when the app closes and give it back at the
/// next start.
public struct StoryProgress: Codable, Equatable, Sendable {
    /// 1 to 11.
    public internal(set) var chapter = 1
    /// Whether this chapter has been shown.
    public internal(set) var isSeen = false
    /// The last day the show ran on, counted in days from January 1, 2001.
    public internal(set) var lastDay: Int?
    /// The scenes chosen last, newest at the end.
    public internal(set) var recentScenes: [SceneID] = []
    /// On an island with a day of its own: every scene that was on, each once,
    /// the latest at the end.
    public internal(set) var dayScenes: [SceneID] = []

    public init() {}

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        chapter = min(max(try values.decode(Int.self, forKey: .chapter), 1), Story.chapters.count)
        isSeen = try values.decode(Bool.self, forKey: .isSeen)
        lastDay = try values.decodeIfPresent(Int.self, forKey: .lastDay)
        let recent = try values.decodeIfPresent([SceneID].self, forKey: .recentScenes) ?? []
        recentScenes = Array(recent.suffix(Self.recentLimit))
        let day = try values.decodeIfPresent([SceneID].self, forKey: .dayScenes) ?? []
        noteDay(day.filter { IslandDay.byID[$0] != nil })
    }

    static let recentLimit = 8

    mutating func note(_ scenes: [SceneID]) {
        recentScenes = Array((recentScenes + scenes).suffix(Self.recentLimit))
    }

    mutating func noteDay(_ scenes: [SceneID]) {
        for scene in scenes {
            dayScenes.removeAll { $0 == scene }
            dayScenes.append(scene)
        }
    }

    /// Opens the next chapter if a new day has come and the last one was seen.
    mutating func begin(day: Int) {
        guard let last = lastDay else {
            lastDay = day
            return
        }
        if day > last {
            if isSeen {
                chapter = chapter % Story.chapters.count + 1
                isSeen = false
            }
            lastDay = day
        } else if day < last - Story.trustedStepBack {
            // The date was far ahead for a while. Waiting for it to come round
            // could take years, so carry on from today instead.
            lastDay = day
        }
    }

    mutating func finishChapter(day: Int) {
        isSeen = true
        lastDay = max(lastDay ?? day, day)
    }
}

enum Story {
    static let chapters: [SceneID] = [
        SceneID("MARY", 2), SceneID("JOHNNY", 2), SceneID("SUZY", 1), SceneID("MARY", 3), SceneID("MARY", 1),
        SceneID("JOHNNY", 3), SceneID("MARY", 4), SceneID("MARY", 5), SceneID("SUZY", 2), SceneID("JOHNNY", 6),
        SceneID("JOHNNY", 1),
    ]

    /// Days the date can go back, for travel or a small correction, before it
    /// is taken as the new date.
    static let trustedStepBack = 2

    static func scene(_ chapter: Int) -> Scene {
        // Every chapter is in the catalog, which a test checks.
        SceneCatalog.scene(chapters[min(max(chapter, 1), chapters.count) - 1])!
    }

    /// The raft grows until he leaves on it.
    static func raftStage(chapter: Int) -> Int? {
        chapter >= 8 ? nil : min(max(chapter - 1, 1), 5)
    }
}
