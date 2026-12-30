import XCTest
@testable import CastawayEngine

final class ShowTests: XCTestCase {
    private func plainSettings(scene: SceneID? = nil) -> ShowSettings {
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.fades = false
        settings.forcedScene = scene
        return settings
    }

    /// Plays one scene and returns how many updates it took.
    private func length(of id: SceneID, files: GameFiles, seed: UInt64) -> Int {
        let show = Show(files: files, seed: seed, settings: plainSettings(scene: id), clock: TestClock().clock)
        var updates = 0
        repeat {
            show.step()
            updates += 1
        } while show.currentScene != nil && updates < 20_000
        return updates
    }

    func testEverySceneReachesItsEnd() throws {
        let files = try GameFixture.files()
        for id in Show.allScenes {
            for seed in 1...20 {
                let seconds = Double(length(of: id, files: files, seed: UInt64(seed))) * 0.055
                XCTAssertGreaterThan(seconds, 5, "\(id), seed \(seed)")
                XCTAssertLessThan(seconds, id == SceneID("ACTIVITY", 1) ? 14 * 60 : 240, "\(id), seed \(seed)")
            }
        }
    }

    func testScenesOfFixedLengthTakeAsLongAsTheyShould() throws {
        let files = try GameFixture.files()
        let expected: [(String, Double)] = [
            ("JOHNNY 1", 19), ("SUZY 1", 30), ("BUILDING 1", 14), ("VISITOR 4", 7), ("MARY 3", 47), ("MARY 5", 25),
        ]
        for (name, seconds) in expected {
            let id = try XCTUnwrap(SceneID(name))
            XCTAssertEqual(Double(length(of: id, files: files, seed: 1)) * 0.055, seconds, accuracy: 1.2, name)
        }
    }

    func testEveryWaitReachesItsEnd() throws {
        let files = try GameFixture.files()
        for wait in Place.allCases.flatMap(\.waits) {
            let screenplay = try XCTUnwrap(files.screenplays[wait.id.fileName])
            var timesStood = 0
            for seed in 1...20 {
                var player = try XCTUnwrap(ScenePlayer(files: files, screenplay: screenplay, part: wait.id.part, origin: .zero))
                var dice = Dice(seed: UInt64(seed)), time = Timebase(), stage = Stage(), sounds: [Int] = []
                var stoodPlainly = false
                while !player.isOver, time.updates < 10_000 {
                    player.applyRules(time: time, dice: &dice)
                    stoodPlainly = stoodPlainly || player.isStandingPlainly
                    player.show(on: &stage, time: time, dice: &dice, sounds: &sounds)
                    time.moveOn()
                }
                XCTAssertLessThan(time.updates, 10_000, "\(wait.id), seed \(seed)")
                if stoodPlainly { timesStood += 1 }
            }
            // That's when the show can cut in. By chance a wait is sometimes
            // over by itself before that.
            if wait.facing != nil { XCTAssertGreaterThanOrEqual(timesStood, 15, "\(wait.id)") }
        }
    }

    func testTheSameSeedGivesTheSameShow() throws {
        let files = try GameFixture.files()
        func fingerprint(seed: UInt64) -> [Int] {
            let show = Show(files: files, seed: seed, clock: TestClock().clock)
            return (0..<6000).flatMap { number -> [Int] in
                let sounds = show.step().sounds
                return number % 50 == 0 ? sounds + [show.picture.hashOfPixels] : sounds
            }
        }
        XCTAssertEqual(fingerprint(seed: 3), fingerprint(seed: 3))
        XCTAssertNotEqual(fingerprint(seed: 3), fingerprint(seed: 4))
    }

    func testABreakIsNotMadeUpFor() throws {
        let show = Show(files: try GameFixture.files(), seed: 1, clock: TestClock().clock)
        XCTAssertFalse(show.advance(by: 0.01).isPictureNew)
        XCTAssert(show.advance(by: 0.05).isPictureNew)
        show.advance(by: 3600)
        // Still in the two seconds of the opening picture.
        let intro = show.picture
        show.advance(by: 0.06)
        XCTAssertEqual(show.picture, intro)
        show.isPaused = true
        XCTAssertFalse(show.advance(by: 1).isPictureNew)
    }

    func testSoundCanBeOff() throws {
        var settings = plainSettings(scene: SceneID("BUILDING", 1))
        let files = try GameFixture.files()
        func sounds() -> Int {
            let show = Show(files: files, seed: 1, settings: settings, clock: TestClock().clock)
            return (0..<250).reduce(0) { count, _ in count + show.step().sounds.count }
        }
        XCTAssertGreaterThan(sounds(), 0)
        settings.isSoundOn = false
        XCTAssertEqual(sounds(), 0)
    }

    func testForcedLooksAreUsed() throws {
        var settings = plainSettings()
        settings.light = .alwaysNight
        settings.forcedChapter = 5
        let show = Show(files: try GameFixture.files(), seed: 1, settings: settings, clock: TestClock().clock)
        show.step()
        XCTAssertEqual(show.sessionScenes.last, SceneID("MARY", 1))
        XCTAssertEqual(show.progress, StoryProgress(), "forcing a chapter leaves the real story alone")
    }

    func testTwoWeeksOfShowMoveTheStoryOn() throws {
        let clock = TestClock()
        var progress = StoryProgress()
        let files = try GameFixture.files()
        var chapters: [Int] = []
        for day in 0..<14 {
            let show = Show(files: files, seed: UInt64(day), settings: plainSettings(), progress: progress, clock: clock.clock)
            // An hour and a half a day, at noon by the clock.
            for _ in 0..<98_000 { show.step() }
            // A chapter can wait in vain for its chance, but not for days.
            progress = show.progress
            chapters.append(progress.chapter)
            clock.date += 86_400
        }
        XCTAssertGreaterThanOrEqual(Set(chapters).count, 7)
        for (one, next) in zip(chapters, chapters.dropFirst()) { XCTAssert(next == one || next == one % 11 + 1) }
    }

    func testThePassingShipHidesTheDecoration() throws {
        let files = try GameFixture.files()
        func pictures(_ decoration: ShowSettings.Decoration) -> [[UInt8]] {
            var settings = plainSettings(scene: SceneID("VISITOR", 3))
            settings.decoration = decoration
            let show = Show(files: files, seed: 1, settings: settings, clock: TestClock().clock)
            var pictures: [[UInt8]] = []
            repeat {
                show.step()
                pictures.append(show.picture.pixels)
            } while show.currentScene != nil && pictures.count < 1000
            return pictures
        }
        let plain = pictures(.none)
        for holiday in Holiday.allCases {
            let decorated = pictures(.always(holiday))
            XCTAssertEqual(decorated.count, plain.count)
            XCTAssertNotEqual(decorated[0], plain[0], "\(holiday)")
            // From when the ship comes in at the left, what's in front of the
            // island is its side, in one color, and nothing may show on it.
            let edge = 250 * ShowPicture.width
            let side = plain[plain.count - 2][edge]
            let arrival = try XCTUnwrap(plain.firstIndex { $0[edge] == side })
            XCTAssertGreaterThan(arrival, plain.count / 2)
            let before = arrival - 1 // Johnny has left by then.
            var covered = 0
            for number in arrival..<plain.count {
                for place in plain[number].indices where plain[number][place] == side && plain[before][place] != side {
                    if decorated[before][place] != plain[before][place] { covered += 1 }
                    if decorated[number][place] != side { 
                        return XCTFail("""
                            \(holiday), picture \(number) of \(plain.count), ship from \(arrival), \
                            x \(place % ShowPicture.width), y \(place / ShowPicture.width): \
                            \(decorated[number][place]) in front of \(side), before \(decorated[before][place]) and \(plain[before][place])
                            """)
                    }
                }
            }
            XCTAssertGreaterThan(covered, 1000, "\(holiday)")
        }
    }

    func testSessionsLastAFewMinutes() throws {
        let files = try GameFixture.files()
        for hour in [12, 0] {
            let clock = TestClock(hour: hour)
            let show = Show(files: files, seed: 4, settings: plainSettings(), clock: clock.clock)
            var lengths = [0], scenes: [SceneID] = []
            while lengths.count <= 60 {
                show.step()
                if show.sessionScenes != scenes {
                    scenes = show.sessionScenes
                    lengths.append(0)
                }
                lengths[lengths.count - 1] += 1
            }
            let minutes = lengths.dropFirst().dropLast().map { Double($0) * 0.055 / 60 }
            let average = minutes.reduce(0, +) / Double(minutes.count)
            print("Sessions at \(hour): \(average) minutes on average, \(minutes.min()!) to \(minutes.max()!).")
            XCTAssert((2.5...5).contains(average), "\(hour): \(average)")
        }
    }

    func testAnUpdateIsQuick() throws {
        let show = Show(files: try GameFixture.files(), seed: 2, clock: TestClock().clock)
        let start = Date()
        for _ in 0..<2000 { show.step() }
        let milliseconds = Date().timeIntervalSince(start) * 1000 / 2000
        print("One update takes \(milliseconds) ms.")
        #if !DEBUG
        XCTAssertLessThan(milliseconds, 5)
        #endif
    }
}

private extension ShowPicture {
    var hashOfPixels: Int {
        // Not `hashValue`, which is different at every start.
        pixels.reduce(17) { ($0 &* 31) &+ Int($1) }
    }
}
