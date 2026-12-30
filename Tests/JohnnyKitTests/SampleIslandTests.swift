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

    /// Every scene shows something and comes to an end by itself.
    func testEverySceneEnds() throws {
        let files = try SampleIsland.load(from: folder).files
        for scene in Show.allScenes {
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
            XCTAssertLessThan(updates, 3000, "\(scene) doesn't end")
            XCTAssertGreaterThan(updates, 20, "\(scene) is over at once")
            XCTAssertTrue(hasMoved, "\(scene) stands still")
        }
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
