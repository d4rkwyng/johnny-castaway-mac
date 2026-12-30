import Foundation

/// Random numbers that come out the same for the same seed on every machine
/// and every Swift version.
struct Dice: Sendable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// A Weyl sequence through a mixing function (the published SplitMix64
    /// constants).
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    mutating func number(in range: ClosedRange<Int>) -> Int {
        let choices = UInt64(range.upperBound - range.lowerBound) + 1
        return range.lowerBound + Int(next().multipliedFullWidth(by: choices).high)
    }

    /// True once in so many times on average.
    mutating func oneIn(_ times: Int) -> Bool { number(in: 1...max(1, times)) == 1 }

    mutating func pick<T>(_ items: [T]) -> T? {
        items.isEmpty ? nil : items[number(in: 0...(items.count - 1))]
    }

    /// Picks by weight. With no weight at all, every item is as likely.
    mutating func pick<T>(_ items: [T], weight: (T) -> Int) -> T? {
        let total = items.reduce(0) { $0 + max(0, weight($1)) }
        guard total > 0 else { return pick(items) }
        var left = number(in: 1...total)
        for item in items {
            left -= max(0, weight(item))
            if left <= 0 { return item }
        }
        return items.last
    }
}
