import Foundation
import XCTest
@testable import CastawayEngine

/// The real game files, for tests that need them. They can't be part of this
/// repository, so set CASTAWAY_GAME_FILES to the folder they are in.
enum GameFixture {
    static let folder = ProcessInfo.processInfo.environment["CASTAWAY_GAME_FILES"].map {
        URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
    }

    private static let shared: Result<GameFiles, any Error>? = folder.map { folder in
        Result { try GameFiles(folder: folder) }
    }

    static func files() throws -> GameFiles {
        guard let shared else { throw XCTSkip("CASTAWAY_GAME_FILES is not set.") }
        return try shared.get()
    }

    static func rawFiles() throws -> (index: Data, volume: Data) {
        guard let folder else { throw XCTSkip("CASTAWAY_GAME_FILES is not set.") }
        return (try Data(contentsOf: folder.appendingPathComponent(GameFiles.indexName)),
                try Data(contentsOf: folder.appendingPathComponent(GameFiles.volumeName)))
    }
}

/// A clock a test can move.
final class TestClock {
    var date: Date
    let calendar: Calendar

    init(year: Int = 2026, month: Int = 6, day: Int = 1, hour: Int = 12) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        self.calendar = calendar
        date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    var clock: Show.Clock { Show.Clock(calendar: calendar) { self.date } }
}

/// Writes little-endian values, to build small files for tests.
struct ByteWriter {
    var bytes: [UInt8] = []

    mutating func word(_ values: Int...) {
        for value in values {
            let word = UInt16(truncatingIfNeeded: value)
            bytes += [UInt8(word & 0xFF), UInt8(word >> 8)]
        }
    }

    mutating func long(_ value: UInt32) {
        word(Int(value & 0xFFFF), Int(value >> 16))
    }

    mutating func text(_ text: String, width: Int) {
        bytes += Array(text.utf8) + [UInt8](repeating: 0, count: width - text.utf8.count)
    }
}
