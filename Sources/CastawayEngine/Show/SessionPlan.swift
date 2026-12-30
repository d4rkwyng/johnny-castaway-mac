import Foundation

/// What happens in one session: which scenes, in which order, and how the
/// island looks meanwhile.
struct SessionPlan: Sendable {
    let scenes: [Scene]
    let setting: Setting
    /// The chapter that is one of the scenes, if any.
    let chapter: Int?
}

struct SessionPlanner {
    static let lowTideShift = -120...0
    /// How many scenes come before the closing one, if enough of them fit.
    static let openers = 3...6

    let settings: ShowSettings
    let progress: StoryProgress
    let isNight: Bool
    let holiday: Holiday?

    func plan(dice: inout Dice) -> SessionPlan {
        if let id = settings.forcedScene, let scene = SceneCatalog.scene(id) {
            let night = isNight || scene.is(.night)
            // A chapter by itself still gets the raft of its own day.
            let ownChapter = Story.chapters.firstIndex(of: id).map { $0 + 1 }
            return SessionPlan(
                scenes: [scene],
                setting: setting(
                    for: [scene], isNight: night, storyChapter: ownChapter ?? storyChapter, dice: &dice),
                chapter: nil)
        }

        let chapter = chapterToPlay(dice: &dice)
        let story = chapter.map(Story.scene)
        var scenes: [Scene] = story.map { [$0] } ?? []

        let openers = dice.number(in: Self.openers)
        if story?.is(.closes) != true { add(closing: true, to: &scenes, dice: &dice) }
        for _ in 0..<openers { add(closing: false, to: &scenes, dice: &dice) }

        // The picking was by what limits the others most. Now put them in order.
        let closing = scenes.filter { $0.is(.closes) }
        var order = scenes.filter { !$0.is(.closes) }
        for index in order.indices.dropFirst() { order.swapAt(index, dice.number(in: 0...index)) }
        order += closing

        return SessionPlan(
            scenes: order,
            setting: setting(for: order, isNight: isNight, storyChapter: storyChapter, dice: &dice),
            chapter: chapter)
    }

    private var storyChapter: Int { settings.forcedChapter ?? progress.chapter }

    private func chapterToPlay(dice: inout Dice) -> Int? {
        if let forced = settings.forcedChapter { return min(max(forced, 1), Story.chapters.count) }
        guard !progress.isSeen else { return nil }
        // The date is at its best in the dark.
        let isWellTimed = isNight && Story.chapters[progress.chapter - 1] == SceneID("MARY", 1)
        return dice.oneIn(isWellTimed ? 2 : 6) ? progress.chapter : nil
    }

    // MARK: Choosing

    private func add(closing: Bool, to scenes: inout [Scene], dice: inout Dice) {
        let common = Self.commonShift(scenes)
        let fitting = SceneCatalog.all.filter { scene in
            scene.is(.closes) == closing && !scene.is(.chapter)
                && !scenes.contains { $0.id == scene.id }
                && scene.shift?.overlaps(common) != false
                && !scene.is(isNight ? .daylight : .night)
                && !(scene.is(.needsRaft) && Story.raftStage(chapter: storyChapter) == nil)
        }
        let fresh = fitting.filter { !progress.recentScenes.contains($0.id) }
        // A closing scene is a must. Better one that was on lately than none.
        let choices = fresh.isEmpty && closing ? fitting : fresh
        guard !choices.isEmpty,
              let scene = dice.pick(choices, weight: { ($0.is(.rare) ? 1 : 2) * ($0.is(.night) ? 3 : 1) })
        else { return }
        scenes.append(scene)
    }

    /// The sideways moves of the island that suit all these scenes.
    static func commonShift(_ scenes: [Scene]) -> ClosedRange<Int> {
        scenes.compactMap(\.shift).reduce(-272...40) { $0.clamped(to: $1) }
    }

    private func setting(for scenes: [Scene], isNight: Bool, storyChapter: Int, dice: inout Dice) -> Setting {
        var shift = Self.commonShift(scenes)
        let tide: Tide
        if let forced = settings.tide {
            tide = forced
        } else if scenes.contains(where: { $0.is(.touchesWater) }) || !shift.overlaps(Self.lowTideShift) {
            tide = .high
        } else {
            tide = dice.oneIn(2) ? .low : .high
        }
        if tide == .low, shift.overlaps(Self.lowTideShift) { shift = shift.clamped(to: Self.lowTideShift) }

        return Setting(
            isNight: isNight,
            tide: tide,
            offset: Point(x: dice.number(in: shift), y: dice.number(in: tide == .low ? -20...35 : -20...100)),
            raftStage: scenes.contains { $0.is(.ownRaft) } ? nil : Story.raftStage(chapter: storyChapter),
            holiday: holiday)
    }
}
