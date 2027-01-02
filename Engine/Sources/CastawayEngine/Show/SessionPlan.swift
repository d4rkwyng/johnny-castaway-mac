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
    /// What the next session of a day of its own is made of.
    struct Program {
        let part: IslandDay.Part
        /// Whether another part, or nothing, was on before.
        let isNew: Bool
        /// How the island is now. It stays like that if it can.
        var now: Setting?
    }

    static let widestShift = -272...0
    /// Where the island is in most sessions. Scripts are drawn for a place 20
    /// pixels higher.
    static let usualPlace = Point(x: 0, y: 20)
    /// Where it is when a scene is drawn for an island on the left.
    static let leftPlace = Point(x: -Scene.leftDrawingShift, y: 30)
    /// Anywhere else it can be.
    static let elsewhere = (x: -222...0, y: -20...100)
    /// How many scenes come before the closing one, if enough of them fit.
    static let openers = 3...15
    /// The chapter that is at its best in the dark.
    static let date = SceneID("MARY", 1)

    let settings: ShowSettings
    let progress: StoryProgress
    let isNight: Bool
    let holiday: Holiday?

    func plan(dice: inout Dice) -> SessionPlan {
        if let id = settings.forcedScene, let scene = SceneCatalog.scene(id) {
            let part = IslandDay.parts.first { ($0.opening + $0.pool).contains(id) }
            let night = isNight || scene.is(.night)
            // A chapter by itself still gets the raft of its own day.
            let ownChapter = Story.chapters.firstIndex(of: id).map { $0 + 1 }
            var setting = setting(
                for: [scene], within: limits(after: [scene], dice: &dice), isNight: night,
                storyChapter: ownChapter ?? storyChapter)
            setting.sky = part?.sky
            return SessionPlan(scenes: [scene], setting: setting, chapter: nil)
        }

        let isFirst = settings.playsChapterFirst && settings.forcedChapter == nil && !progress.isSeen
        let chapter = isFirst ? progress.chapter : chapterToPlay(dice: &dice)
        let story = chapter.map(Story.scene)
        var scenes: [Scene] = story.map { [$0] } ?? []

        // Among many scenes there is nearly always one that needs high tide,
        // and one that suits only one place. So these are settled first, and
        // the scenes are chosen to suit them.
        let limits = self.limits(after: scenes, dice: &dice)
        if isFirst, let story, story.is(.closes) {
            // Nothing can follow it, so it is a session by itself. The date is
            // an evening one, and by chance it would mostly come by day.
            let isEvening = isNight || story.id == Self.date
            return SessionPlan(
                scenes: scenes,
                setting: setting(for: scenes, within: limits, isNight: isEvening, storyChapter: storyChapter),
                chapter: chapter)
        }
        if story?.is(.closes) != true { add(closing: true, to: &scenes, within: limits, dice: &dice) }
        for _ in 0..<dice.number(in: Self.openers) {
            add(closing: false, to: &scenes, within: limits, dice: &dice)
        }

        // The picking was by what limits the others most. Now put them in order.
        let closing = scenes.filter { $0.is(.closes) }
        var order = scenes.filter { !$0.is(.closes) }
        for index in order.indices.dropFirst() { order.swapAt(index, dice.number(in: 0...index)) }
        if isFirst, let index = order.firstIndex(where: { $0.id == story?.id }) {
            order.insert(order.remove(at: index), at: 0)
        }
        order += closing

        return SessionPlan(
            scenes: order,
            setting: setting(
                for: order, within: limits, isNight: isNight, storyChapter: storyChapter),
            chapter: chapter)
    }

    /// A session of the crab's day. What it hasn't done for longest comes first,
    /// so little comes back before everything else was on.
    func plan(_ program: Program, dice: inout Dice) -> SessionPlan {
        let part = program.part, isNight = part.sky == nil
        let opening = (program.isNew ? part.opening : []).compactMap(SceneCatalog.scene)
        let pool = part.pool.compactMap(SceneCatalog.scene)
        var chosen: [Scene] = []
        // The later a scene was on, the higher its number. This goes on where the
        // last launch stopped.
        let shown = Dictionary(uniqueKeysWithValues: progress.dayScenes.enumerated().map { ($1, $0) })
        let hasFindBehindIt = !IslandDay.finds.isDisjoint(with: progress.dayScenes.suffix(IslandDay.betweenFinds))

        func group(of scene: Scene) -> Set<SceneID> {
            IslandDay.alike.first { $0.contains(scene.id) } ?? [scene.id]
        }
        func lastShown(_ scene: Scene) -> Int {
            // Those that are alike take turns.
            group(of: scene).map { shown[$0] ?? -1 }.max() ?? -1
        }
        func pick(from scenes: [Scene]) -> Scene? {
            let done = Set(chosen.map(\.id))
            var left = scenes.filter { scene in
                !done.contains(scene.id)
                    && group(of: scene).isDisjoint(with: done)
                    && !(hasFindBehindIt && IslandDay.finds.contains(scene.id))
            }
            // Of those that are alike, only what was on longest ago.
            left = left.filter { scene in
                let own = shown[scene.id] ?? -1
                return group(of: scene).allSatisfy { other in
                    !left.contains { $0.id == other } || own <= shown[other] ?? -1
                }
            }
            left.sort { lastShown($0) < lastShown($1) }
            let never = left.prefix { lastShown($0) < 0 }
            let oldest = never.isEmpty ? left.prefix(max(2, left.count / 4)) : never
            let fresh = oldest.filter { !progress.recentScenes.contains($0.id) }
            // Those that are alike have one chance together, however many they are.
            var kinds: [[Scene]] = []
            for scene in fresh.isEmpty ? Array(oldest) : fresh {
                if let kind = kinds.firstIndex(where: { group(of: $0[0]).contains(scene.id) }) {
                    kinds[kind].append(scene)
                } else {
                    kinds.append([scene])
                }
            }
            return dice.pick(kinds).flatMap { dice.pick($0) }
        }

        // The first choice settles where the island is. If too little suits
        // that place, it's the usual one, which suits nearly everything.
        if let scene = pick(from: pool) { chosen.append(scene) }
        var limits = self.limits(after: opening + chosen, dice: &dice)
        let other = limits
        if let now = program.now { limits = Limits(place: now.offset, tide: settings.tide ?? now.tide) }
        func fits(_ scene: Scene) -> Bool {
            scene.suits(limits.place) && !(settings.tide == nil && limits.tide == .low && scene.is(.touchesWater))
        }
        if !(opening + chosen).allSatisfy(fits) || pool.filter(fits).count < part.count { limits = other }
        // At low tide, or with the island far to one side, little suits it. Once
        // that was all on, it's the usual place and tide again.
        let rested = pool.filter { lastShown($0) < 0 || lastShown($0) < progress.dayScenes.count - IslandDay.betweenQuiet }
        if !isNight, rested.filter(fits).count < part.count,
           (opening + chosen).allSatisfy({ $0.suits(Self.usualPlace) }) {
            limits = Limits(place: Self.usualPlace, tide: settings.tide ?? .high)
        }
        if pool.filter(fits).count < part.count, (opening + chosen).allSatisfy({ $0.suits(Self.usualPlace) }) {
            limits = Limits(place: Self.usualPlace, tide: settings.tide ?? .high)
        }
        // A night has little but sleep, so it needs all there is of that.
        let sleeping = isNight ? IslandDay.sleeping.compactMap(SceneCatalog.scene) : []
        if !sleeping.allSatisfy(fits), (opening + chosen).allSatisfy({ $0.suits(Self.usualPlace) }) {
            limits = Limits(place: Self.usualPlace, tide: settings.tide ?? .high)
        }
        while chosen.count < part.count, let scene = pick(from: pool.filter(fits)) { chosen.append(scene) }
        chosen = chosen.filter { part.early.contains($0.id) }
            + chosen.filter { !part.early.contains($0.id) && !part.late.contains($0.id) }
            + chosen.filter { part.late.contains($0.id) }

        var scenes = opening
        if isNight {
            // The first time it was still up. Later it gets up for a moment.
            if !program.isNew { scenes += [IslandDay.gettingUp].compactMap(SceneCatalog.scene) }
            scenes += chosen + [IslandDay.goingToBed].compactMap(SceneCatalog.scene)
            for _ in 0..<IslandDay.sleepsPerSession {
                guard let scene = pick(from: sleeping.filter(fits)) else { break }
                chosen.append(scene)
                scenes.append(scene)
            }
        } else {
            let quiet = IslandDay.quiet.compactMap(SceneCatalog.scene).filter {
                fits($0) && (lastShown($0) < 0 || lastShown($0) < progress.dayScenes.count - IslandDay.betweenQuiet)
            }
            for (number, scene) in chosen.enumerated() {
                scenes.append(scene)
                guard number % 2 == 1, let between = pick(from: quiet) else { continue }
                chosen.append(between)
                scenes.append(between)
            }
        }
        var setting = self.setting(for: scenes, within: limits, isNight: isNight, storyChapter: storyChapter)
        setting.sky = part.sky
        return SessionPlan(scenes: scenes, setting: setting, chapter: nil)
    }

    private var storyChapter: Int { settings.forcedChapter ?? progress.chapter }

    private func chapterToPlay(dice: inout Dice) -> Int? {
        if let forced = settings.forcedChapter { return min(max(forced, 1), Story.chapters.count) }
        guard !progress.isSeen else { return nil }
        // The date is at its best in the dark.
        let isWellTimed = isNight && Story.chapters[progress.chapter - 1] == Self.date
        return dice.oneIn(isWellTimed ? 2 : 4) ? progress.chapter : nil
    }

    // MARK: Choosing

    /// What is settled about the island before most scenes are chosen.
    private struct Limits {
        var place: Point
        var tide: Tide
    }

    /// The chances are from 84 sessions of the original. The island was in its
    /// usual place in 46, on the left in 7, and elsewhere in 31. Low tide
    /// came 7 times. Other recordings show it in all of these places.
    private func limits(after scenes: [Scene], dice: inout Dice) -> Limits {
        let shift = Self.commonShift(scenes)
        let suitsUsualPlace = shift.contains(Self.usualPlace.x)
        let hasAnyHeight = scenes.contains { $0.is(.anyHeight) }
        let isDry = !scenes.contains { $0.is(.touchesWater) }
        let tide = settings.tide ?? (isDry && dice.oneIn(10) ? .low : .high)

        let elsewhere = shift.clamped(to: Self.elsewhere.x)
        let place: Point
        if !shift.overlaps(Self.elsewhere.x) || (shift.contains(Self.leftPlace.x) && dice.oneIn(12)) {
            place = Self.leftPlace
        } else if suitsUsualPlace, (elsewhere.count == 1 && !hasAnyHeight) || dice.number(in: 1...5) <= 2 {
            place = Self.usualPlace
        } else {
            place = Point(x: dice.number(in: elsewhere), y: dice.number(in: Self.elsewhere.y))
        }
        return Limits(place: place, tide: tide)
    }

    private func add(closing: Bool, to scenes: inout [Scene], within limits: Limits, dice: inout Dice) {
        // Whoever fixes the tide in the settings wants all scenes with it.
        let isDry = settings.tide == nil && limits.tide == .low
        let fitting = SceneCatalog.all.filter { scene in
            scene.is(.closes) == closing && !scene.is(.chapter)
                && !scenes.contains { $0.id == scene.id }
                && scene.suits(limits.place)
                && !scene.is(isNight ? .daylight : .night)
                && !(isDry && scene.is(.touchesWater))
                && !(scene.is(.needsRaft) && Story.raftStage(chapter: storyChapter) == nil)
        }
        let fresh = fitting.filter { !progress.recentScenes.contains($0.id) }
        // Better one that was on lately than none.
        let choices = fresh.isEmpty ? fitting : fresh
        guard !choices.isEmpty,
              let scene = dice.pick(choices, weight: { ($0.is(.rare) ? 1 : 2) * ($0.is(.night) ? 3 : 1) })
        else { return }
        scenes.append(scene)
    }

    /// The sideways moves of the island that suit all these scenes.
    static func commonShift(_ scenes: [Scene]) -> ClosedRange<Int> {
        scenes.compactMap(\.shift).reduce(widestShift) { $0.clamped(to: $1) }
    }

    private func setting(
        for scenes: [Scene], within limits: Limits, isNight: Bool, storyChapter: Int
    ) -> Setting {
        Setting(
            isNight: isNight,
            tide: limits.tide,
            offset: limits.place,
            raftStage: scenes.contains { $0.is(.ownRaft) } ? nil : Story.raftStage(chapter: storyChapter),
            holiday: scenes.contains { $0.is(.undecorated) } ? nil : holiday)
    }
}
