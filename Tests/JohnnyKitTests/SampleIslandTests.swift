//
//  Johnny Castaway — the island that plays before the game files are there.
//

import CastawayEngine
import Foundation
import XCTest
@testable import JohnnyKit

final class SampleIslandTests: XCTestCase {
    private let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ios/JohnnyCastaway/Sample")

    func testLoads() throws {
        let sample = try SampleIsland.load(from: folder)
        XCTAssertTrue(sample.isSample)
        XCTAssertTrue(SoundPlayer(folder: sample.directory).hasSounds)
    }

    /// How the Mac app and the screensaver find it, and what the preview in
    /// System Settings shows of it.
    func testLoadsFromABundle() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent("SampleBundle-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: parent) }
        // Two of them, because a Bundle remembers what it didn't find.
        func makeApp(_ name: String, withSample: Bool) throws -> Bundle {
            let app = parent.appendingPathComponent(name)
            let resources = app.appendingPathComponent("Contents/Resources")
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
            if withSample { try fm.copyItem(at: folder, to: resources.appendingPathComponent("Sample")) }
            return try XCTUnwrap(Bundle(url: app))
        }
        XCTAssertThrowsError(try SampleIsland.load(from: makeApp("Without.app", withSample: false)))
        let sample = try SampleIsland.load(from: makeApp("With.app", withSample: true))
        XCTAssertTrue(sample.isSample)
        XCTAssertNotEqual(sample.files.stillPicture(), Show(files: sample.files).picture)
    }

    /// Every scene shows something and comes to an end by itself. They run side
    /// by side, because playing them all takes minutes in a debug build.
    func testEverySceneEnds() throws {
        let files = try SampleIsland.load(from: folder).files
        let scenes = Show.allScenes + Show.islandDayScenes
        let lock = NSLock()
        var problems: [String] = []
        DispatchQueue.concurrentPerform(iterations: scenes.count) { index in
            guard let problem = Self.problem(in: scenes[index], files: files) else { return }
            lock.lock()
            problems.append(problem)
            lock.unlock()
        }
        XCTAssertEqual(problems, [])
    }

    private static func problem(in scene: SceneID, files: GameFiles) -> String? {
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.wipes = false
        settings.forcedScene = scene
        let show = Show(files: files, seed: 1, settings: settings)
        show.step()
        let first = show.picture
        var hasMoved = false
        var updates = 0
        while show.currentScene == scene, updates < 3000 {
            show.step()
            hasMoved = hasMoved || show.picture != first
            updates += 1
        }
        if updates >= 3000 { return "\(scene) doesn't end" }
        if updates <= 20 { return "\(scene) is over at once" }
        return hasMoved ? nil : "\(scene) stands still"
    }

    /// The raft in the distance plays once, and the show can begin.
    func testArrivalPlaysOnce() throws {
        let files = try SampleIsland.load(from: folder).files
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ArrivalTests"))
        defer { defaults.removePersistentDomain(forName: "ArrivalTests") }
        var pictures = 0, ends = 0
        let runner = ShowRunner(files: files, sound: nil, story: StoryKeeper(defaults: defaults), scene: .arrival) { _ in
            pictures += 1
        }
        runner.onEnd = { ends += 1 }
        runner.restart()
        var seconds = 0.0
        while ends == 0, seconds < 90 {
            runner.advance(by: 0.055)
            seconds += 0.055
        }
        XCTAssertEqual(ends, 1)
        XCTAssertEqual(seconds, 10, accuracy: 3)
        XCTAssertGreaterThan(pictures, 100)
        XCTAssertFalse(runner.isRunning)
        XCTAssertFalse(Show.allScenes.contains(.arrival), "it must never come by chance")
    }

    /// The crab's day is as long as Johnny's, six hours and then two of night. It
    /// gets up once, sleeps for most of the night, and does everything it can.
    func testCrabHasAWholeDay() throws {
        let files = try SampleIsland.load(from: folder).files
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.wipes = false
        var now = Date(timeIntervalSince1970: 1_798_707_600) // 9:00 UTC
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let show = Show(files: files, seed: 4, settings: settings, clock: Show.Clock(calendar: calendar) { now })
        var sessions: [[SceneID]] = []
        while sessions.count <= 96 {
            show.step()
            sessions.append(show.sessionScenes)
            show.startNewSession()
            now += 5 * 60
        }
        func crab(_ numbers: Int...) -> [SceneID] { numbers.map { SceneID("CRAB", $0) } }
        let asleep = crab(40, 41, 42, 43, 51, 52, 53, 54, 55, 56, 57, 58)
        XCTAssertEqual(sessions.indices.filter { sessions[$0].contains(crab(1)[0]) }, [0, 96], "it gets up once a day")
        for (index, session) in sessions.enumerated() {
            XCTAssertEqual(Set(session).count, session.count)
            let isNight = (72..<96).contains(index)
            XCTAssertEqual(session.contains(crab(29)[0]), isNight, "it goes to bed at night, session \(index)")
            if isNight { XCTAssertTrue(Set(asleep).isSuperset(of: session.suffix(5)), "and sleeps") }
        }
        // Somebody who watches all night doesn't see the same sleep again soon.
        let night = sessions[72..<96].joined().filter(asleep.contains)
        for (index, scene) in night.enumerated() {
            XCTAssertFalse(night.dropFirst(index + 1).prefix(7).contains(scene), "\(scene) is back too soon")
        }
        XCTAssertEqual(Set(sessions.joined()), Set(Show.islandDayScenes))
    }

    /// While it sleeps, it's always there, to the last picture of each scene. Only
    /// under a palm leaf (51) it can't be seen for a moment.
    func testCrabNeverVanishesInItsSleep() throws {
        let files = try SampleIsland.load(from: folder).files
        let scenes = [29, 40, 41, 42, 43, 52, 53, 54, 55, 56, 57, 58].map { SceneID("CRAB", $0) }
        let lock = NSLock()
        var problems: [String] = []
        DispatchQueue.concurrentPerform(iterations: scenes.count) { index in
            var settings = ShowSettings()
            settings.showsIntro = false
            settings.wipes = false
            settings.decoration = .none
            settings.light = .alwaysNight
            settings.forcedScene = scenes[index]
            let show = Show(files: files, seed: 1, settings: settings)
            var updates = 0, fewest = Int.max
            show.step()
            while show.currentScene == scenes[index], updates < 3000 {
                // Bright red. What is left of the trunk has 484 of it, and the crab asleep 200.
                fewest = min(fewest, show.picture.pixels[(200 * 640)...].reduce(0) { $0 + ($1 == 12 ? 1 : 0) })
                show.step()
                updates += 1
            }
            guard fewest < 600 else { return }
            lock.lock()
            problems.append("\(scenes[index]): \(fewest)")
            lock.unlock()
        }
        XCTAssertEqual(problems, [])
    }

    /// A whale swims by behind the lanterns, not in front of them.
    func testTheSeaIsBehindTheDecorations() throws {
        let files = try SampleIsland.load(from: folder).files
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.wipes = false
        settings.light = .alwaysDay
        settings.decoration = .always(.newYear)
        settings.forcedScene = SceneID("CRAB", 11)
        let show = Show(files: files, seed: 3, settings: settings)
        show.step()
        // The lanterns and the upper part of their pole, which the crab doesn't reach.
        let sheet = try XCTUnwrap(files.sprites("HOLIDAY.BMP")), lanterns = try XCTUnwrap(sheet[3])
        func isWhole(_ place: Point) -> Bool {
            (0..<80).allSatisfy { y in
                (0..<lanterns.width).allSatisfy { x in
                    let color = sheet.pixels[lanterns.offset + y * lanterns.width + x]
                    return color == 0 || show.picture.pixels[(place.y + y) * 640 + place.x + x] == color
                }
            }
        }
        let places = (-152...40).flatMap { x in (0...100).map { Point(x: 361 + x, y: 155 + $0) } }
        let place = try XCTUnwrap(places.first(where: isWhole), "there are no lanterns")
        var updates = 0
        while show.currentScene == SceneID("CRAB", 11), updates < 3000 {
            XCTAssertTrue(isWhole(place), "something is in front of the lanterns at update \(updates)")
            show.step()
            updates += 1
        }
        XCTAssertGreaterThan(updates, 300)
    }

    /// From the evening to the night the light takes its time.
    func testNightFallsSlowly() throws {
        let files = try SampleIsland.load(from: folder).files
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.decoration = .none
        var now = Date(timeIntervalSince1970: 1_798_727_400) // 14:30 UTC
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let show = Show(files: files, seed: 3, settings: settings, clock: Show.Clock(calendar: calendar) { now })
        show.step()
        now += 3600
        while show.sessionCount < 2 { show.step() }
        var reds = [Int(show.picture.palette[15].red)]
        for _ in 0..<700 {
            show.step()
            reds.append(Int(show.picture.palette[15].red))
        }
        XCTAssertEqual(reds[0], 255)
        XCTAssertLessThan(reds[700], 190)
        for (before, after) in zip(reds, reds.dropFirst()) { XCTAssertTrue((0...2).contains(before - after)) }
    }

    /// A fire doesn't get dark with the night, and it lights up what's near it.
    func testFireLightsUpTheNight() throws {
        let files = try SampleIsland.load(from: folder).files
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.decoration = .none
        settings.forcedScene = SceneID("CRAB", 28)
        settings.light = .alwaysNight
        let show = Show(files: files, seed: 1, settings: settings)
        show.step()
        XCTAssertEqual(show.picture.palette.count, 16)
        XCTAssertLessThan(show.picture.rgbaReds.max() ?? 0, 190)
        for _ in 0..<270 { show.step() }
        XCTAssertGreaterThan(show.picture.palette.count, 16)
        let reds = show.picture.rgbaReds
        XCTAssertEqual(reds.max(), 255)
        XCTAssertLessThan(reds[0], 190, "the sky far away stays dark")
        XCTAssertGreaterThan(reds.filter { $0 > 230 }.count, 3000, "the sand is lit too")
        #if canImport(CoreGraphics)
        XCTAssertNotNil(show.picture.cgImage())
        #endif
    }

    /// The crab writes the name once. After that it's there already.
    func testTitlePlaysInFullOnlyOnce() throws {
        let files = try SampleIsland.load(from: folder).files
        XCTAssertTrue(files.hasMovingTitle)
        func seconds(short: Bool) -> Double {
            var settings = ShowSettings()
            settings.isIntroShort = short
            let show = Show(files: files, seed: 1, settings: settings)
            var updates = 0
            while show.sessionScenes.isEmpty, updates < 2000 {
                show.step()
                updates += 1
            }
            return Double(updates) * 0.055
        }
        XCTAssertEqual(seconds(short: false), 20, accuracy: 2)
        XCTAssertEqual(seconds(short: true), 6, accuracy: 1.5)

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SampleTitleTests"))
        defaults.removePersistentDomain(forName: "SampleTitleTests")
        defer { defaults.removePersistentDomain(forName: "SampleTitleTests") }
        let story = StoryKeeper(defaults: defaults)
        let runner = ShowRunner(files: files, sound: nil, story: story) { _ in }
        XCTAssertFalse(story.hasSeenTitle)
        runner.restart()
        XCTAssertTrue(story.hasSeenTitle)
        runner.stop()
    }

    /// The real story must not move on while only the sample plays.
    func testKeepsItsOwnStory() throws {
        XCTAssertNotEqual(StoryKeeper.sampleSuite, Bundle.main.bundleIdentifier)
        let real = try XCTUnwrap(UserDefaults(suiteName: "SampleIslandTests"))
        defer { real.removePersistentDomain(forName: "SampleIslandTests") }
        let story = StoryKeeper(defaults: real)
        let before = story.progress
        let sample = StoryKeeper.forSample()
        sample.restart()
        sample.skipToNextDay()
        XCTAssertEqual(sample.progress.chapter, 2)
        XCTAssertEqual(story.progress, before)
        sample.restart()
    }
}

private extension ShowPicture {
    var rgbaReds: [UInt8] {
        let rgba = rgba()
        return stride(from: 0, to: rgba.count, by: 4).map { rgba[$0] }
    }
}
