import Foundation

/// Counts updates and the script ticks that have gone by, from one clock.
struct Timebase: Sendable {
    static let updateMilliseconds = 55
    static let tickMilliseconds = 16

    private(set) var updates = 0

    /// Ticks at the present update.
    var tick: Int { updates * Self.updateMilliseconds / Self.tickMilliseconds }

    /// Whether a number of ticks has gone by. Asked after showing something, so
    /// what comes next shows one update later.
    func isUp(_ ticks: Int, since began: Int) -> Bool { tick - began >= ticks }

    mutating func moveOn() { updates += 1 }

    static func updates(seconds: Double) -> Int {
        Int((seconds * 1000 / Double(updateMilliseconds)).rounded(.up))
    }

    static func ticks(seconds: Double) -> Int { Int(seconds * 1000) / tickMilliseconds }
}
