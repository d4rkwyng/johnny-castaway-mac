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
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { clock.speedMultiplier = 1000 }
        let start = ProcessInfo.processInfo.systemUptime
        try clock.waitTicks(3000)  // a minute at normal speed
        #expect(ProcessInfo.processInfo.systemUptime - start < 20)
    }

    @Test func cancelEndsAPausedWait() {
        let clock = RealTimeClock()
        clock.setPaused(true)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { clock.cancel() }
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
