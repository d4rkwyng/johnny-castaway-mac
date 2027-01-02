import Foundation
import XCTest
@testable import CastawayEngine

/// Looks at every picture of every scene of our own island. It takes minutes, so it
/// only runs by Scripts/check-island.sh, which also keeps pictures of what it finds.
final class ClippingTests: XCTestCase {
    private static let sample = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ios/JohnnyCastaway/Sample")

    func testNothingClips() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let output = environment["ISLAND_CHECK"] else { throw XCTSkip("Run Scripts/check-island.sh") }
        let sample = environment["ISLAND_FILES"].map { URL(fileURLWithPath: $0) } ?? Self.sample
        let files = try GameFiles(
            index: Data(contentsOf: sample.appendingPathComponent("SAMPLE.MAP")),
            volume: Data(contentsOf: sample.appendingPathComponent("SAMPLE.001")))
        let only = Set((environment["ISLAND_SCENES"] ?? "").split(separator: " ").compactMap { Int($0) })
        let scenes = Show.islandDayScenes.filter { only.isEmpty || only.contains($0.part) }
        let found = Found()
        // The days first, because they take longest.
        let days = only.isEmpty ? IslandWatcher.days : []
        DispatchQueue.concurrentPerform(iterations: days.count + scenes.count) { index in
            var watcher = IslandWatcher(files: files)
            let looks = index < days.count ? [days[index]] : IslandWatcher.looks(for: scenes[index - days.count], files: files)
            found.add(looks.flatMap { watcher.watch($0, missingFor: Self.longestAway, updates: 12_000) })
        }
        let faults = found.all.filter { !Self.isMeant($0) }
        // Mostly the same thing is wrong wherever the island is.
        let groups = Dictionary(grouping: faults, by: Group.key).values
            .map { Group(fault: $0[0], count: $0.count) }
            .sorted { $0.place < $1.place }
        try Self.report(groups, files: files, folder: URL(fileURLWithPath: output))
        for group in groups { print("FAULT", group.description) }
        XCTAssertEqual(groups.count, 0, "See \(output)/index.html")
    }

    // MARK: What is meant to be so

    /// In its nap (13) it's under a heap of sand with a gull on it, for hide and seek (68) it digs itself in, with its
    /// mask (73) it dives, and under its weights (74) it has to dig itself out.
    private static func longestAway(_ scene: SceneID?) -> Int {
        switch scene {
        case SceneID("CRAB", 73): return 300
        case SceneID("CRAB", 13), SceneID("CRAB", 68), SceneID("CRAB", 74): return 120
        default: return 45
        }
    }

    /// By size, because the numbers of the pictures change whenever one is added.
    private static let signs: Set<String> = [
        "18 × 16", // a heart
        "18 × 18", "13 × 17", // notes
        "63 × 53", // what it dreams of or says
        "15 × 15", "13 × 13", "25 × 25", // bubbles
        "95 × 111", // what it sees in its telescope
    ]

    private static func isAtThePalm(_ fault: IslandWatcher.Fault) -> Bool { abs(fault.place.x - fault.palm.x) < 50 }

    private static func isMeant(_ fault: IslandWatcher.Fault) -> Bool {
        func isSize(_ size: String) -> Bool { fault.what.hasPrefix("something \(size)") }
        // What it keeps behind the palm comes up out of the sand there, and sinks into it again.
        if fault.kind == .appears || fault.kind == .vanishes, fault.height <= 15, isAtThePalm(fault), fault.place.y < fault.palm.y {
            return true
        }
        switch (fault.kind, fault.scene?.part) {
        case (.appears, _) where signs.contains(where: isSize), (.vanishes, _) where signs.contains(where: isSize): return true
        case (.wrongOrder, 25): return isSize("68 × 36") // The lady sits close to it.
        case (.wrongOrder, 21): return isSize("83 × 33") // The rain cloud hangs over its head.
        case (.appears, 48), (.vanishes, 48): return isSize("17 × 17") // It juggles faster than one can follow.
        case (.appears, 21), (.vanishes, 21): return isSize("65 × 7") || isSize("89 × 2") // It rains from the cloud, or it doesn't.
        // Things fly out from behind the palm, faster than one can follow.
        case (.appears, 15), (.appears, 25), (.appears, 37), (.appears, 38),
             (.vanishes, 15), (.vanishes, 25), (.vanishes, 37), (.vanishes, 38):
            return isAtThePalm(fault)
        case (.vanishes, 22): return isSize("83 × 9") // A log becomes part of the raft.
        case (.vanishes, 23), (.vanishes, 28), (.vanishes, 79): return isSize("39 × 11") // The crab has buried what is left of the fire.
        case (.appears, 51): return isSize("88 × 47") // A leaf comes off the palm.
        case (.appears, 56): return isSize("17 × 17") // So does a nut.
        case (.appears, 66): return isAtThePalm(fault) // The easel is large, and comes up and goes down faster than other things.
        case (.vanishes, 66): return isSize("53 × 63") // The painting changes.
        case (.wrongOrder, 67): return fault.what.contains(" × 34 behind") // It stands on its drawing in the sand.
        case (.appears, 60), (.vanishes, 60): return isSize("16 × 25") // It turns the horn round.
        case (.appears, 73): return isSize("35 × 22") && isAtThePalm(fault) // The mask comes up behind the palm.
        case (.appears, 74), (.vanishes, 74):
            return ["15 × 12", "9 × 15", "80 × 6", "73 × 6"].contains(where: isSize) // It lets go of its weights, sinks into the sand, and comes out beside them.
        case (.wrongOrder, 74): return isSize("95 × 21") // It stands behind them.
        case (.wrongOrder, 80): return isSize("56 × 44") || isSize("57 × 50") // The gull sits on the telescope, in front of it all.
        case (.appears, 81), (.vanishes, 81): return isSize("23 × 10") || isSize("17 × 16") // It unrolls a letter, and makes a ball of it.
        case (.wrongOrder, 83): return isSize("134 × ") // The hammock hangs in front of it all.
        default: return false
        }
    }

    private struct Group: CustomStringConvertible {
        let fault: IslandWatcher.Fault
        let count: Int
        var place: (Int, Int) { (fault.scene?.part ?? 0, fault.from - fault.sceneBegan) }

        static func key(_ fault: IslandWatcher.Fault) -> String {
            "\(String(describing: fault.scene)) \(fault.kind) \(fault.what) \(fault.from - fault.sceneBegan)"
        }

        var description: String {
            let from = fault.from - fault.sceneBegan, until = fault.until - fault.sceneBegan
            let time = from == until ? "\(from)" : "\(from) to \(until)"
            return "\(fault.scene?.description ?? "Between scenes"), update \(time): \(fault.what), \(fault.kind.rawValue), at \(fault.place.x),\(fault.place.y) (\(count)×, first with \(fault.look))"
        }
    }

    // MARK: Pictures

    /// A page with three pictures of each: just before, when it happens, and after.
    private static func report(_ groups: [Group], files: GameFiles, folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let plays = Dictionary(grouping: groups.indices) { groups[$0].fault.look }
        for (look, indices) in plays {
            let show = look.show(files)
            let moments = indices.flatMap { index -> [(update: Int, name: String, place: Point)] in
                let fault = groups[index].fault
                let middle = fault.from == fault.until ? fault.from : (fault.from + fault.until) / 2
                let all = [max(0, fault.from - 1), middle, fault.until + 2]
                return all.enumerated().map { ($0.element, "\(index)-\($0.offset).bmp", fault.place) }
            }
            for update in 0...(moments.map(\.update).max() ?? 0) {
                show.step()
                for moment in moments where moment.update == update {
                    try bitmap(show.picture, around: moment.place).write(to: folder.appendingPathComponent(moment.name))
                }
            }
        }
        var page = "<!doctype html><meta charset=utf-8><title>Island check</title><style>body{font:15px system-ui;margin:24px}img{width:480px;margin-right:6px}</style>"
        page += "<h1>\(groups.count) things to look at</h1>"
        for (index, group) in groups.enumerated() {
            page += "<p>\(group)</p>" + (0..<3).map { "<img src='\(index)-\($0).bmp'>" }.joined()
        }
        try Data(page.utf8).write(to: folder.appendingPathComponent("index.html"))
    }

    /// Part of a picture as a BMP file, which needs no help from the system.
    private static func bitmap(_ picture: ShowPicture, around place: Point) -> Data {
        let width = 240, height = 180
        let left = min(max(place.x - width / 2, 0), Canvas.width - width), top = min(max(place.y - height / 2, 0), Canvas.height - height)
        let colors = picture.rgba()
        var data = Data("BM".utf8)
        func add(_ numbers: UInt32...) { for number in numbers { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } } }
        add(UInt32(54 + width * height * 4), 0, 54, 40, UInt32(width), UInt32(height), 1 | 32 << 16, 0, 0, 0, 0, 0, 0)
        for y in (top..<(top + height)).reversed() {
            for x in left..<(left + width) {
                let index = (y * Canvas.width + x) * 4
                data.append(contentsOf: [colors[index + 2], colors[index + 1], colors[index], 255])
            }
        }
        return data
    }

    /// The scenes are played side by side.
    private final class Found: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var all: [IslandWatcher.Fault] = []

        func add(_ faults: [IslandWatcher.Fault]) {
            lock.lock()
            defer { lock.unlock() }
            all += faults
        }
    }
}
