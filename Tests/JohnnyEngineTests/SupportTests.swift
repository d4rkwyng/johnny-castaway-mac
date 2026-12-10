//
//  Johnny Castaway for macOS — synthetic-fixture tests (CI-safe).
//  GPL-3.0-or-later; see LICENSE.
//

import Testing
@testable import JohnnyEngine

@Suite struct SeededRandomTests {

    /// Published SplitMix64 reference outputs for seed 0; golden tests
    /// and per-monitor seeding rely on this sequence never changing.
    @Test func matchesSplitMix64Reference() {
        var rng = SeededRandom(seed: 0)
        #expect(rng.next() == 0xE220_A839_7B1D_CDAF)
        #expect(rng.next() == 0x6E78_9E6A_A1B9_65F4)
        #expect(rng.next() == 0x06C4_5D18_8009_454F)
    }

    @Test func sameSeedSameSequence() {
        var a = SeededRandom(seed: 42)
        var b = SeededRandom(seed: 42)
        for _ in 0..<100 {
            #expect(a.next(upperBound: 1000) == b.next(upperBound: 1000))
        }
    }

    @Test func upperBoundStaysInRange() {
        var rng = SeededRandom(seed: 7)
        for bound in [1, 2, 3, 109, 511] {
            for _ in 0..<500 {
                let v = rng.next(upperBound: bound)
                #expect(v >= 0 && v < bound)
            }
        }
    }
}

@Suite struct ImmediateClockTests {

    @Test func cancelsOnceTickLimitExceeded() throws {
        let clock = ImmediateClock(tickLimit: 10)
        try clock.waitTicks(10)  // exactly at the limit is still allowed
        #expect(clock.elapsedTicks == 10)
        #expect(throws: EngineCancelled.self) { try clock.waitTicks(1) }
    }
}
