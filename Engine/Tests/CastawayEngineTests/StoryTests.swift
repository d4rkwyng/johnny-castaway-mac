import XCTest
@testable import CastawayEngine

final class StoryTests: XCTestCase {
    func testEveryChapterIsInTheCatalog() {
        XCTAssertEqual(Story.chapters.count, 11)
        for id in Story.chapters { XCTAssertEqual(SceneCatalog.scene(id)?.is(.chapter), true, "\(id)") }
        XCTAssertEqual(SceneCatalog.all.filter { $0.is(.chapter) }.count, 11)
    }

    func testAChapterOpensOnlyOnANewDayAndAfterTheLastWasSeen() {
        var progress = StoryProgress()
        progress.begin(day: 100)
        progress.begin(day: 101)
        XCTAssertEqual(progress.chapter, 1, "not seen yet")
        progress.finishChapter(day: 101)
        progress.begin(day: 101)
        XCTAssertEqual(progress.chapter, 1, "still the same day")
        progress.begin(day: 100)
        XCTAssertEqual(progress.chapter, 1, "the date went back")
        progress.begin(day: 105)
        XCTAssertEqual(progress.chapter, 2, "one chapter, however long the break")
        XCTAssertFalse(progress.isSeen)
    }

    func testTheStoryStartsOver() {
        var progress = StoryProgress()
        for day in 0..<11 {
            progress.begin(day: day)
            XCTAssertEqual(progress.chapter, day + 1)
            progress.finishChapter(day: day)
        }
        progress.begin(day: 11)
        XCTAssertEqual(progress.chapter, 1)
    }

    func testADateFarAheadDoesNotStopTheStory() {
        var progress = StoryProgress()
        progress.begin(day: 30_000)
        progress.finishChapter(day: 30_000)
        progress.begin(day: 100)
        XCTAssertEqual(progress.chapter, 1)
        progress.begin(day: 101)
        XCTAssertEqual(progress.chapter, 2)
    }

    func testSavedProgressIsCheckedWhenRead() throws {
        var progress = StoryProgress()
        progress.begin(day: 7)
        progress.note((0..<20).map { SceneID("FISHING", $0) })
        let copy = try JSONDecoder().decode(StoryProgress.self, from: JSONEncoder().encode(progress))
        XCTAssertEqual(copy, progress)
        XCTAssertEqual(copy.recentScenes.count, StoryProgress.recentLimit)
        let odd = Data(#"{"chapter": 900, "isSeen": false}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(StoryProgress.self, from: odd).chapter, 11)
    }

    func testHeInvitesHerOnlyAfterHisMessage() {
        // Day 6: the picture of himself and Suzy in the bottle. Day 7: the
        // mermaid leaves in tears. Day 8: he sails away.
        XCTAssertEqual(Story.chapters[5...7], [SceneID("JOHNNY", 3), SceneID("MARY", 4), SceneID("MARY", 5)])
    }

    func testTheRaftGrows() {
        XCTAssertEqual((1...11).map(Story.raftStage), [1, 1, 2, 3, 4, 5, 5, nil, nil, nil, nil])
    }

    func testNightAndHolidays() {
        let cycle = ShowSettings.Light.cycle(startHour: 9)
        XCTAssertFalse(cycle.isNight(minuteOfDay: 9 * 60))
        XCTAssertFalse(cycle.isNight(minuteOfDay: 14 * 60 + 59))
        XCTAssert(cycle.isNight(minuteOfDay: 15 * 60))
        XCTAssertFalse(cycle.isNight(minuteOfDay: 17 * 60))
        XCTAssert(cycle.isNight(minuteOfDay: 7 * 60 + 30))
        let real = ShowSettings.Light.realNight(fromHour: 20, toHour: 6)
        XCTAssert(real.isNight(minuteOfDay: 60))
        XCTAssertFalse(real.isNight(minuteOfDay: 6 * 60))
        XCTAssertEqual(Holiday(month: 1, day: 1), .newYear)
        XCTAssertEqual(Holiday(month: 12, day: 23), .christmas)
        XCTAssertNil(Holiday(month: 12, day: 26))
    }

    func testPlansKeepToTheRules() {
        for night in [false, true] {
            var progress = StoryProgress()
            var dice = Dice(seed: night ? 1 : 2)
            var seen: Set<SceneID> = []
            for _ in 0..<3000 {
                let plan = SessionPlanner(settings: ShowSettings(), progress: progress, isNight: night, holiday: nil)
                    .plan(dice: &dice)
                XCTAssert(plan.scenes.last!.is(.closes))
                XCTAssertEqual(plan.scenes.filter { $0.is(.closes) }.count, 1)
                XCTAssertEqual(Set(plan.scenes.map(\.id)).count, plan.scenes.count)
                for scene in plan.scenes {
                    if let shift = scene.shift { XCTAssert(shift.contains(plan.setting.offset.x), "\(scene.id)") }
                    if scene.is(.touchesWater) { XCTAssertEqual(plan.setting.tide, .high) }
                    if !scene.is(.chapter) { XCTAssertFalse(scene.is(night ? .daylight : .night)) }
                    seen.insert(scene.id)
                }
                XCTAssert((-20...100).contains(plan.setting.offset.y))
                progress.note(plan.scenes.map(\.id))
            }
            let possible = SceneCatalog.all.filter { !$0.is(night ? .daylight : .night) && !$0.is(.chapter) }
            for scene in possible { XCTAssert(seen.contains(scene.id), "\(scene.id) never comes up") }
        }
    }

    func testTheIslandChangesPlaceAndTide() {
        for night in [false, true] {
            var progress = StoryProgress()
            var dice = Dice(seed: 3)
            var low = 0, lowElsewhere = 0, lowFishing = 0, elsewhere = 0, counts: [Int] = []
            for _ in 0..<2000 {
                let plan = SessionPlanner(settings: ShowSettings(), progress: progress, isNight: night, holiday: nil)
                    .plan(dice: &dice)
                progress.note(plan.scenes.map(\.id))
                if plan.setting.tide == .low {
                    low += 1
                    if plan.setting.offset != SessionPlanner.usualPlace { lowElsewhere += 1 }
                    if plan.scenes.contains(where: { $0.id.file == "FISHING" }) { lowFishing += 1 }
                }
                if plan.setting.offset != SessionPlanner.usualPlace { elsewhere += 1 }
                counts.append(plan.scenes.count)
            }
            let average = Double(counts.reduce(0, +)) / 2000
            print("night \(night): \(low / 20)% at low tide, \(elsewhere / 20)% elsewhere, \(average) scenes.")
            XCTAssertGreaterThan(low, 100)
            XCTAssertGreaterThan(lowElsewhere, 20)
            XCTAssertGreaterThan(lowFishing, 20)
            // It was elsewhere in 38 of 84 sessions of the original.
            XCTAssert((700...1100).contains(elsewhere))
            XCTAssertGreaterThan(average, 6)
        }
    }

    func testChaptersMoveTheIslandAsInTheOriginal() {
        func places(_ id: SceneID) -> [Point] {
            var settings = ShowSettings()
            settings.forcedScene = id
            var dice = Dice(seed: 4)
            return (0..<200).map { _ in
                SessionPlanner(settings: settings, progress: StoryProgress(), isNight: false, holiday: nil)
                    .plan(dice: &dice).setting.offset
            }
        }
        for part in [1, 3] {
            let date = places(SceneID("MARY", part))
            XCTAssert(date.allSatisfy { $0.x == 0 })
            XCTAssertGreaterThan(Set(date.map(\.y)).count, 20)
        }
        XCTAssertEqual(Set(places(SceneID("MARY", 2)).map(\.y)), [20])
        XCTAssertGreaterThan(Set(places(SceneID("MARY", 5)).map(\.x)).count, 20)
    }

    func testAChapterCanComeFirst() {
        var settings = ShowSettings()
        settings.playsChapterFirst = true
        var progress = StoryProgress()
        var dice = Dice(seed: 5)
        for day in 1...11 {
            progress.begin(day: day)
            func plan() -> SessionPlan {
                SessionPlanner(settings: settings, progress: progress, isNight: false, holiday: nil).plan(dice: &dice)
            }
            let first = plan()
            XCTAssertEqual(first.chapter, day)
            XCTAssertEqual(first.scenes.first?.id, Story.chapters[day - 1])
            XCTAssertEqual(first.scenes.last?.is(.closes), true)
            XCTAssertEqual(first.setting.isNight, day == 5, "day \(day)")
            XCTAssertEqual(first.setting.raftStage, Story.raftStage(chapter: day))
            progress.finishChapter(day: day)
            XCTAssertNil(plan().chapter, "only once a day")
        }
    }

    func testAStoryDayBeginsWithDaylight() {
        XCTAssertEqual(ShowSettings().light.startOfDay, 9)
        XCTAssertEqual(ShowSettings.Light.cycle(startHour: 7).startOfDay, 7)
        XCTAssertEqual(ShowSettings.Light.realNight(fromHour: 20, toHour: 6).startOfDay, 6)
    }

    func testNoDecorationWhenTheShipPasses() {
        func holiday(_ file: String, _ part: Int) -> Holiday? {
            var settings = ShowSettings()
            settings.forcedScene = SceneID(file, part)
            var dice = Dice(seed: 1)
            return SessionPlanner(settings: settings, progress: StoryProgress(), isNight: false, holiday: .christmas)
                .plan(dice: &dice).setting.holiday
        }
        XCTAssertNil(holiday("VISITOR", 3))
        XCTAssertEqual(holiday("VISITOR", 5), .christmas)
    }

    func testTheRaftStandsUntilHeLeavesOnIt() {
        func raft(_ scene: String, _ part: Int) -> Int? {
            var settings = ShowSettings()
            settings.forcedScene = SceneID(scene, part)
            var dice = Dice(seed: 1)
            return SessionPlanner(settings: settings, progress: StoryProgress(), isNight: false, holiday: nil)
                .plan(dice: &dice).setting.raftStage
        }
        // He stands on it when they break up, and that scene doesn't draw one.
        XCTAssertEqual(raft("MARY", 4), 5)
        XCTAssertNil(raft("MARY", 5))
        XCTAssertEqual(raft("WALKSTUF", 2), 1)
        XCTAssertEqual(raft("JOHNNY", 2), 1)
        XCTAssertNil(raft("JOHNNY", 6))
        XCTAssertEqual(raft("FISHING", 1), 1)
    }

    func testNoRaftIsBuiltOnceHeHasLeft() {
        let building = SceneID("WALKSTUF", 2)
        for chapter in 1...Story.chapters.count {
            var settings = ShowSettings()
            settings.forcedChapter = chapter
            var dice = Dice(seed: UInt64(chapter))
            var built = 0
            for _ in 0..<1000 {
                let plan = SessionPlanner(settings: settings, progress: StoryProgress(), isNight: false, holiday: nil)
                    .plan(dice: &dice)
                guard plan.scenes.contains(where: { $0.id == building }) else { continue }
                built += 1
                XCTAssertNotNil(plan.setting.raftStage)
            }
            if chapter >= 8 { XCTAssertEqual(built, 0, "chapter \(chapter)") }
        }
    }
}
