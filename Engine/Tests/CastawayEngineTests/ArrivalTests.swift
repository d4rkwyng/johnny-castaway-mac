import Foundation
import XCTest
@testable import CastawayEngine

final class ArrivalTests: XCTestCase {
    /// The files are added while the crab's island is on, and the sky must not
    /// jump to another time of day for the arrival.
    func testTheArrivalHasTheSkyOfTheHour() throws {
        let sample = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ios/JohnnyCastaway/Sample")
        let files = try GameFiles(
            index: Data(contentsOf: sample.appendingPathComponent("SAMPLE.MAP")),
            volume: Data(contentsOf: sample.appendingPathComponent("SAMPLE.001")))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        var skies: Set<Int?> = []
        for hour in 0..<24 {
            let now = Date(timeIntervalSince1970: 1_798_761_600 + Double(hour) * 3600)
            let clock = Show.Clock(calendar: calendar) { now }
            var settings = ShowSettings()
            settings.showsIntro = false
            for seed: UInt64 in 1...4 {
                let day = Show(files: files, seed: seed, settings: settings, clock: clock)
                day.step()
                settings.forcedScene = .arrival
                let arrival = Show(files: files, seed: seed, settings: settings, clock: clock)
                arrival.step()
                settings.forcedScene = nil
                let before = try XCTUnwrap(day.stage.scenery).setting, after = try XCTUnwrap(arrival.stage.scenery).setting
                XCTAssertEqual(after.isNight, before.isNight, "at \(hour):00")
                XCTAssertEqual(after.sky, before.sky, "at \(hour):00")
                skies.insert(after.sky)
            }
        }
        XCTAssertEqual(skies.count, 4, "three skies by day and one at night")
    }
}
