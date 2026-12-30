//
//  Johnny Castaway — the show inside the app: the saved story, controls and
//  sounds. The last suite needs the original files; see JC_ASSET_DIR.
//

import CastawayEngine
import CoreGraphics
import Foundation
import Testing
@testable import JohnnyKit

/// Preferences of its own for each test.
private final class Scratch {
    let name = "jc-tests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let story: StoryKeeper

    init() {
        defaults = UserDefaults(suiteName: name)!
        story = StoryKeeper(defaults: defaults)
    }
    deinit { defaults.removePersistentDomain(forName: name) }
}

private let originalFiles: GameFiles? = ProcessInfo.processInfo.environment["JC_ASSET_DIR"]
    .flatMap { try? GameFiles(folder: URL(fileURLWithPath: $0)) }

@Suite struct StoryKeeperTests {
    @Test func beginsOnDayOne() {
        #expect(Scratch().story.progress == StoryProgress())
    }

    @Test func progressIsKept() throws {
        let scratch = Scratch()
        let show = Show(files: try SyntheticGame().gameFiles())
        for _ in 0..<200 { show.step() }
        #expect(!show.progress.recentScenes.isEmpty)
        scratch.story.progress = show.progress
        #expect(StoryKeeper(defaults: scratch.defaults).progress == show.progress)
    }

    /// People who update keep the day they had reached.
    @Test func dayFromVersion3IsTakenOver() {
        let scratch = Scratch()
        scratch.defaults.set(7, forKey: "storyCurrentDay")
        scratch.defaults.set(363, forKey: "storyLastDate")
        #expect(scratch.story.progress.chapter == 7)
        #expect(!scratch.story.progress.isSeen)
        scratch.story.restart()
        #expect(scratch.story.progress.chapter == 1)
    }

    @Test func oddSavedValuesAreHarmless() {
        let scratch = Scratch()
        scratch.defaults.set(99, forKey: "storyCurrentDay")
        #expect(scratch.story.progress.chapter == 11)
        scratch.defaults.set(Data([1, 2, 3]), forKey: "storyProgress")
        #expect(scratch.story.progress.chapter == 11)
    }

    @Test func skippingWrapsAfterDay11() {
        let story = Scratch().story
        story.progress = StoryKeeper.beginning(ofDay: 10)
        story.skipToNextDay()
        #expect(story.progress.chapter == 11)
        story.skipToNextDay()
        #expect(story.progress.chapter == 1)
    }

    @Test func goingBackWrapsBeforeDay1() {
        let story = Scratch().story
        story.progress = StoryKeeper.beginning(ofDay: 2)
        story.goBackADay()
        #expect(story.progress.chapter == 1)
        story.goBackADay()
        #expect(story.progress.chapter == 11)
        #expect(!story.progress.isSeen)
    }
}

@Suite struct SoundTests {
    @Test func chapterChimeIsTheFirstFile() {
        #expect(SoundPlayer.fileNumber(for: 25) == 0)
        #expect((1...24).allSatisfy { SoundPlayer.fileNumber(for: $0) == $0 })
    }

    @Test func missingFilesAreSilent() {
        let player = SoundPlayer(folder: URL(fileURLWithPath: "/nowhere"))
        #expect(!player.hasSounds)
        player.play(3)
        player.silence()
    }
}

/// On the main thread, because that is where a runner belongs.
@MainActor @Suite struct ShowRunnerTests {
    private func runner(
        _ scratch: Scratch, _ files: GameFiles, scene: SceneID? = nil, onPicture: @escaping (CGImage) -> Void = { _ in }
    ) -> ShowRunner {
        // Paused, so only the test moves it on.
        let runner = ShowRunner(
            files: files, sound: nil, story: scratch.story, scene: scene, showsIntro: false, onPicture: onPicture)
        runner.isPaused = true
        return runner
    }

    private func play(_ runner: ShowRunner, seconds: Double) {
        for _ in 0..<Int(seconds * 20) { runner.advance(by: 0.05) }
    }

    @Test func storyIsSavedWhilePlaying() throws {
        let scratch = Scratch()
        let runner = runner(scratch, try SyntheticGame().gameFiles())
        runner.restart()
        play(runner, seconds: 5)
        #expect(!scratch.story.progress.recentScenes.isEmpty)
        #expect(runner.storyDay == 1)
    }

    @Test func pretendDateLeavesTheStoryAlone() throws {
        let scratch = Scratch()
        scratch.story.progress = StoryKeeper.beginning(ofDay: 4)
        let before = scratch.story.progress
        let runner = runner(scratch, try SyntheticGame().gameFiles())
        runner.dateOffset = 86_400 * 100
        runner.restart()
        play(runner, seconds: 120)
        #expect(scratch.story.progress == before)
        #expect(runner.storyDay == 4)
    }

    /// Options > Reset while a screensaver plays on a second display.
    @Test func changeFromElsewhereIsTakenOver() throws {
        let scratch = Scratch()
        scratch.story.progress = StoryKeeper.beginning(ofDay: 5)
        let files = try SyntheticGame().gameFiles()
        let one = runner(scratch, files), two = runner(scratch, files)
        one.restart()
        two.restart()
        play(one, seconds: 30)
        play(two, seconds: 30)
        #expect(scratch.story.progress.chapter == 5)
        scratch.story.restart()
        play(one, seconds: 60)
        play(two, seconds: 60)
        #expect(scratch.story.progress.chapter == 1)
        #expect(one.storyDay == 1 && two.storyDay == 1)
    }

    /// A chapter seen on one display counts on the other.
    @Test func finishedChapterIsNotLost() throws {
        let scratch = Scratch()
        let files = try SyntheticGame().gameFiles()
        let runners = [runner(scratch, files), runner(scratch, files)]
        runners.forEach { $0.restart() }
        var wasSeen = false
        for _ in 0..<6000 {
            runners.forEach { $0.advance(by: 0.25) }
            if scratch.story.progress.isSeen { wasSeen = true }
            #expect(!wasSeen || scratch.story.progress.isSeen)
        }
        #expect(wasSeen)
    }

    @Test func higherSpeedShowsMore() throws {
        let files = try SyntheticGame().gameFiles()
        var saved: [Int] = []
        for speed in [1.0, 50.0] {
            let scratch = Scratch()
            let runner = runner(scratch, files)
            runner.speed = speed
            var sessions = 0
            runner.restart()
            runner.onStoryChange = { sessions += 1 }
            play(runner, seconds: 20)
            saved.append(sessions)
        }
        #expect(saved[1] > saved[0] * 10)
    }

    /// Waking up more often than pictures come only costs energy.
    @Test func timerWakesOncePerPicture() async throws {
        let runner = ShowRunner(files: try SyntheticGame().gameFiles(), sound: nil, story: Scratch().story) { _ in }
        runner.restart()
        // Other tests can keep the main thread, and with it the timer, for long.
        for _ in 0..<100 where runner.wakeUps == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        let before = runner.wakeUps, start = ProcessInfo.processInfo.systemUptime
        try await Task.sleep(nanoseconds: 2_000_000_000)
        let seconds = ProcessInfo.processInfo.systemUptime - start
        runner.stop()
        // 18 updates a second. A busy machine can only lower the number.
        #expect(before > 0 && Double(runner.wakeUps - before) <= seconds * 22.5)
    }

    /// A hidden window rests, and resting is not the same as being paused.
    @Test func hiddenShowRests() async throws {
        let runner = ShowRunner(files: try SyntheticGame().gameFiles(), sound: nil, story: Scratch().story) { _ in }
        runner.isHidden = true
        runner.restart()
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(runner.wakeUps == 0 && !runner.isPaused)
        runner.isHidden = false
        for _ in 0..<100 where runner.wakeUps == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(runner.wakeUps > 0)
        runner.stop()
    }

    @Test func stoppedShowDoesNothing() throws {
        var pictures = 0
        let runner = runner(Scratch(), try SyntheticGame().gameFiles()) { _ in pictures += 1 }
        runner.step()
        runner.restart()
        runner.stop()
        play(runner, seconds: 1)
        #expect(pictures == 0 && !runner.isRunning)
    }

    /// Smooth colors change the picture at once, also during a pause.
    @Test func smoothColorsNeedNoNewPicture() throws {
        var pictures: [CGImage] = []
        let runner = runner(Scratch(), try SyntheticGame().gameFiles()) { pictures.append($0) }
        runner.blendsDithering = true
        #expect(pictures.isEmpty)
        runner.restart()
        runner.step()
        let count = pictures.count
        runner.blendsDithering = true
        #expect(pictures.count == count)
        runner.blendsDithering = false
        #expect(count > 0 && pictures.count == count + 1)
    }

    /// A real timer moves the show on, and a pause stops it.
    @Test func timerRunsUntilPaused() async throws {
        var pictures = 0
        let files = try originalFiles ?? SyntheticGame().gameFiles()
        let runner = ShowRunner(files: files, sound: nil, story: Scratch().story) { _ in pictures += 1 }
        runner.restart()
        for _ in 0..<100 where pictures == 0 { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(pictures > 0)
        runner.isPaused = true
        let count = pictures
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(pictures == count)
        runner.stop()
    }
}

/// With the original game files.
@MainActor @Suite(.enabled(if: originalFiles != nil)) struct OriginalFilesTests {
    private func colors(_ image: CGImage) -> Int {
        guard let data = image.dataProvider?.data as Data? else { return 0 }
        return data.withUnsafeBytes { Set($0.bindMemory(to: UInt32.self)).count }
    }

    @Test func stillPictureShowsTheIsland() throws {
        let picture = try #require(originalFiles?.stillPicture())
        #expect(picture.width == 640 && picture.height == 480)
        #expect(colors(picture) > 8)
    }

    @Test func eachStepWhilePausedChangesThePicture() throws {
        var pictures = 0
        let runner = ShowRunner(
            files: try #require(originalFiles), sound: nil, story: Scratch().story, showsIntro: false
        ) { _ in pictures += 1 }
        runner.isPaused = true
        runner.restart()
        for expected in 1...200 {
            runner.step()
            #expect(pictures == expected)
        }
    }

    /// Twelve days, each until its chapter was on: every chapter comes by.
    @Test func theWholeStoryPlays() throws {
        let files = try #require(originalFiles)
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let show = Show(files: files, seed: 7, clock: .init { now })
        var chapters: Set<Int> = []
        for _ in 0..<12 {
            for _ in 0..<(3 * 3600 * 18) where !show.progress.isSeen || show.progress.recentScenes.isEmpty {
                show.step()
            }
            if show.progress.isSeen { chapters.insert(show.progress.chapter) }
            now += 86_400
            // Into the next session, which opens the new day.
            let before = show.progress
            for _ in 0..<(1800 * 18) where show.progress == before { show.step() }
        }
        #expect(chapters == Set(1...11))
    }
}
