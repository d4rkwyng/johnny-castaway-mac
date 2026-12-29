//
//  Johnny Castaway — playability check, clock and story-day tests.
//  GPL-3.0-or-later; see LICENSE.
//

import Fixtures
import Foundation
import Testing
@testable import JohnnyEngine

@Suite struct PlaybackCheckTests {

    private func check(_ game: SyntheticGame) throws {
        try ResourceLibrary(mapData: game.map, resourceData: game.data).validateForPlayback()
    }

    @Test func completeSetPasses() throws { try check(SyntheticGame()) }

    /// Used to pass the import and then crash the app on every launch.
    @Test func emptySetIsRefused() {
        #expect(throws: EngineError.self) { try check(.empty) }
    }

    @Test(arguments: ["TEST.PAL", "INTRO.SCR", "OCEAN02.SCR", "BACKGRND.BMP", "MARY.ADS", "TEST.TTM"])
    func missingResourceIsRefused(name: String) {
        #expect(throws: EngineError.self) { try check(SyntheticGame(omitting: [name])) }
    }

    /// A damaged script used to pass the import, then crash every launch.
    @Test(arguments: [
        [0x02, 0x20, 1, 0],             // SET_COLORS missing an argument
        [0xF0, 0x0F, 0x1F],             // odd length
        [0x2F, 0xF0, 0x41, 0x41],       // LOAD_IMAGE name never ends
        [0x51, 0x10, 6, 0, 0xF0, 0x0F], // sprite slot 6 of 0...5
    ] as [[UInt8]])
    func damagedAnimationIsRefused(ttm: [UInt8]) {
        #expect(throws: EngineError.self) { try check(SyntheticGame(ttm: ttm)) }
    }

    @Test(arguments: [
        [0x05, 0x20, 1, 0],                         // ADD_SCENE missing arguments
        [0x05, 0x20, 10, 0, 1, 0, 1, 0, 0, 0],      // script slot 10 of 0...9
    ] as [[UInt8]])
    func damagedSceneIsRefused(ads: [UInt8]) {
        #expect(throws: EngineError.self) { try check(SyntheticGame(ads: ads)) }
    }

    @Test func intactScriptsPass() throws {
        try check(SyntheticGame(
            ttm: [0x11, 0x11, 1, 0, 0x2F, 0xF0, 0x41, 0x42, 0x43, 0, 0xF0, 0x0F],
            ads: [1, 0, 0x05, 0x20, 1, 0, 1, 0, 1, 0, 0, 0, 0xFF, 0xFF]))
    }

    /// The scene repeats from a tag at the very end of its script, or its
    /// script slot was never loaded: a crash and a freeze.
    @Test(arguments: [1, 2]) func sceneWithNothingToPlayEnds(slot: UInt8) throws {
        let game = SyntheticGame(
            ttm: [0xF0, 0x0F, 0x11, 0x11, 1, 0],
            ads: [1, 0, 0x05, 0x20, slot, 0, 1, 0, 3, 0, 0, 0, 0xFF, 0xFF])
        let library = try ResourceLibrary(mapData: game.map, resourceData: game.data)
        try library.validateForPlayback()
        let engine = Engine(library: library, clock: ImmediateClock(tickLimit: 1000), presenter: nil)
        engine.adsInit()
        engine.adsNoIsland()
        try engine.adsPlay("MARY.ADS", 1)
    }

    /// Tag 1 calls itself, and a random block weighs nothing.
    @Test func endlessOrEmptyScriptsDoNotTrap() throws {
        let game = SyntheticGame(ads: [
            1, 0, 0x10, 0x30, 0x20, 0x30, 0, 0, 0xFF, 0x30, 0x00, 0xF2, 1, 0, 0xFF, 0xFF])
        let library = try ResourceLibrary(mapData: game.map, resourceData: game.data)
        try library.validateForPlayback()
        let engine = Engine(library: library, clock: ImmediateClock(tickLimit: 1000), presenter: nil)
        engine.adsInit()
        engine.adsNoIsland()
        try engine.adsPlay("STAND.ADS", 1)
    }

    @Test func hugeDeclaredSizeThrowsInsteadOfAllocating() {
        for method: UInt8 in [1, 2] {
            var reader = ByteReader([0x01, 0x41])
            #expect(throws: EngineError.self) {
                _ = try Decompressor.decompress(
                    method: method, reader: &reader, inSize: -5, outSize: Int(UInt32.max))
            }
        }
        var reader = ByteReader([0x01, 0x41])
        #expect(throws: EngineError.self) {
            _ = try Decompressor.decompress(
                method: 1, reader: &reader, inSize: 2, outSize: Int(UInt32.max))
        }
    }

    @Test func shortScreenDoesNotTrap() {
        let colors = (0..<256).map { PalResource.Color(r: UInt8($0 & 0x0F), g: 0, b: 0) }
        let palette = Palette(PalResource(name: "T.PAL", colors: colors))
        let scr = ScrResource(name: "T.SCR", flags: 0, width: 640, height: 480, data: [0x11])
        let layer = PixelDecoder.decodeScreen(scr, palette: palette)
        #expect(layer.pixels.count == Layer.width * Layer.height)
        #expect(layer.pixels[0] == palette[1])
    }
}

@Suite struct RealTimeClockTests {

    /// On a thread of its own: with few cores, the waiting tests take every
    /// thread of the shared pool and a queued block would never run.
    private func after(_ seconds: TimeInterval, _ body: @escaping @Sendable () -> Void) {
        Thread { Thread.sleep(forTimeInterval: seconds); body() }.start()
    }

    @Test func waitsAboutTheRightTime() throws {
        let clock = RealTimeClock()
        try clock.waitTicks(0)
        let start = ProcessInfo.processInfo.systemUptime
        try clock.waitTicks(10)
        #expect(ProcessInfo.processInfo.systemUptime - start >= 0.19)
    }

    /// Speeding up has to cut short a wait that is already running.
    @Test func speedChangeAppliesToTheCurrentWait() throws {
        let clock = RealTimeClock()
        after(0.1) { clock.speedMultiplier = 1000 }
        let start = ProcessInfo.processInfo.systemUptime
        try clock.waitTicks(3000)  // a minute at normal speed
        #expect(ProcessInfo.processInfo.systemUptime - start < 20)
    }

    /// Return pressed while playing must not leak into the next pause.
    @Test func stepOnlyCountsWhilePaused() {
        let clock = RealTimeClock()
        clock.step()
        clock.setPaused(true)
        after(0.05) { clock.cancel() }
        #expect(throws: EngineCancelled.self) { try clock.waitTicks(1) }
    }

    @Test func cancelEndsAPausedWait() {
        let clock = RealTimeClock()
        clock.setPaused(true)
        after(0.05) { clock.cancel() }
        #expect(throws: EngineCancelled.self) { try clock.waitTicks(1) }
    }
}

@Suite struct StoryDayTests {

    @Test func skippingWrapsAfterDay11() {
        let store = InMemoryStoryStore()
        store.currentDay = 10
        store.skipToNextDay()
        #expect(store.currentDay == 11)
        store.skipToNextDay()
        #expect(store.currentDay == 1)
    }

    @Test func previewLeavesTheRealStoryAlone() {
        let store = InMemoryStoryStore()
        store.currentDay = 4
        store.lastDate = 100
        let copy = store.previewCopy(on: Date(timeIntervalSince1970: 0))
        copy.currentDay = 9
        #expect(store.currentDay == 4 && store.lastDate == 100)
    }
}

@Suite struct HolidayTests {

    /// Holidays are Gregorian dates even on a device with another calendar.
    @Test func christmasIsFoundOnTheGregorianDate() throws {
        let game = SyntheticGame()
        let library = try ResourceLibrary(mapData: game.map, resourceData: game.data)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let date = try #require(gregorian.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
        let engine = Engine(
            library: library, clock: ImmediateClock(), presenter: nil, dateProvider: { date })
        engine.storyCalculateIslandFromDateAndTime()
        #expect(engine.islandState.holiday == 3)
        #expect(Calendar.story.identifier == .gregorian)
    }
}
