import Foundation

/// An animation script: a run of frames, with numbered sections starting at
/// some of them.
struct Reel: Sendable {
    /// One thing to do while showing a frame.
    enum Cue: Equatable, Sendable {
        case chooseSlot(Int)
        case loadSprites(String)
        case emptySlot
        case loadBackdrop(String)
        case colors(outline: UInt8, fill: UInt8)
        case clip(x1: Int, y1: Int, x2: Int, y2: Int)
        case keep(x: Int, y: Int, width: Int, height: Int)
        case remember(x: Int, y: Int, width: Int, height: Int)
        case putBack(x: Int, y: Int, width: Int, height: Int)
        case dot(x: Int, y: Int)
        case line(x1: Int, y1: Int, x2: Int, y2: Int)
        case box(x: Int, y: Int, width: Int, height: Int)
        case oval(x: Int, y: Int, width: Int, height: Int)
        case sprite(x: Int, y: Int, number: Int, slot: Int, mirrored: Bool)
        case sound(Int)
    }

    /// How long frames last from here on, in ticks.
    enum Pace: Equatable, Sendable {
        case fixed(Int)
        case random(ClosedRange<Int>)
    }

    /// What comes after a frame.
    enum Follow: Equatable, Sendable {
        case nextFrame
        case jump(to: Int)
        case end
    }

    struct Frame: Sendable {
        var cues: [Cue] = []
        var pace: Pace?
        var follow: Follow = .nextFrame
    }

    struct Section: Sendable {
        let number: Int
        let firstFrame: Int
    }

    let name: String
    let frames: [Frame]
    /// In the order in which they appear in the script.
    let sections: [Section]
    /// Names for people, by section number.
    let titles: [Int: String]
    let statedFrameCount: Int

    private let orderByNumber: [Int: Int]

    /// Where a section stands in the script, counted from 0.
    func order(of number: Int) -> Int? { orderByNumber[number] }

    func firstFrame(of number: Int) -> Int? {
        orderByNumber[number].map { sections[$0].firstFrame }
    }

    /// True if the section's own pictures repeat without end on one frame.
    func holdsStill(at frame: Int) -> Bool { frames[frame].follow == .jump(to: frame) }
}

// MARK: - Reading

extension Reel {
    /// The instruction words this format is made of.
    private enum Word {
        static let frameEnd = 0x0FF0
        static let textMarker = 15
    }

    init(entry: ChunkedEntry) throws {
        var pages = ByteReader(try entry.bytes("PAG"))
        guard let stated = try? Int(pages.word()) else { throw entry.damaged("has no frame count") }
        let titles = try entry.container("TTI").numberedTexts("TAG")
        try self.init(
            name: entry.name,
            script: entry.unpacked("TT3"),
            titles: Dictionary(titles.map { ($0.number, $0.text) }, uniquingKeysWith: { first, _ in first }),
            statedFrameCount: stated)
    }

    init(name: String, script: [UInt8], titles: [Int: String], statedFrameCount: Int) throws {
        var drafts: [Draft] = []
        var current = Draft()
        var hasContent = false
        var reader = ByteReader(script)

        do {
            while !reader.isAtEnd {
                let word = Int(try reader.word())
                if word == Word.frameEnd {
                    drafts.append(current)
                    current = Draft()
                    hasContent = false
                    continue
                }
                hasContent = true
                if word & 0xF == Word.textMarker {
                    let start = reader.position
                    let text = try reader.zeroTerminatedText()
                    if (reader.position - start) % 2 != 0 { _ = try reader.byte() }
                    current.add(word: word, text: text.uppercased())
                } else {
                    let arguments = try (0..<(word & 0xF)).map { _ in try reader.signedWord() }
                    current.add(word: word, arguments: arguments)
                }
            }
        } catch is ByteReader.PastEnd {
            throw GameFileError.damaged(entry: name, reason: "has a script that ends too early")
        }
        if hasContent { drafts.append(current) }

        var sections: [Section] = []
        var order: [Int: Int] = [:]
        for (index, draft) in drafts.enumerated() {
            guard let number = draft.section, order[number] == nil else { continue }
            order[number] = sections.count
            sections.append(Section(number: number, firstFrame: index))
        }

        self.name = name
        self.titles = titles
        self.statedFrameCount = statedFrameCount
        self.sections = sections
        orderByNumber = order
        frames = Self.connect(drafts, sectionStarts: sections)
    }

    /// Turns "go to number n" into frame positions.
    private static func connect(_ drafts: [Draft], sectionStarts: [Section]) -> [Frame] {
        var starts: [Int: Int] = [:]
        for section in sectionStarts { starts[section.number] = section.firstFrame }
        var marks: [Int: [Int]] = [:]
        for (index, draft) in drafts.enumerated() {
            for mark in draft.marks { marks[mark, default: []].append(index) }
        }

        /// The frames of the section around a frame.
        func surroundings(of index: Int) -> Range<Int> {
            let from = drafts[...index].lastIndex { $0.section != nil } ?? 0
            let to = drafts[(index + 1)...].firstIndex { $0.section != nil } ?? drafts.count
            return from..<to
        }

        return drafts.enumerated().map { index, draft in
            var frame = draft.frame
            if draft.isLast {
                frame.follow = .end
            } else if let target = draft.jump {
                let nearby = surroundings(of: index)
                let candidates = marks[target] ?? []
                let destination = candidates.first { nearby.contains($0) } ?? starts[target] ?? candidates.first
                frame.follow = destination.map { .jump(to: $0) } ?? .end
            } else if index + 1 == drafts.count || drafts[index + 1].section != nil {
                frame.follow = .end
            }
            return frame
        }
    }

    /// A frame while it's being read, before jumps are connected.
    private struct Draft {
        var frame = Frame()
        var section: Int?
        var marks: [Int] = []
        var jump: Int?
        var isLast = false

        mutating func add(word: Int, text: String) {
            switch word {
            case 0xF02F: frame.cues.append(.loadSprites(text))
            case 0xF01F: frame.cues.append(.loadBackdrop(text))
            default: break
            }
        }

        mutating func add(word: Int, arguments a: [Int]) {
            switch word {
            case 0x0110: isLast = true
            case 0x1021: frame.pace = .fixed(max(0, a[0]))
            case 0x2022: frame.pace = .random(max(0, min(a[0], a[1]))...max(0, a[0], a[1]))
            case 0x1111: section = a[0]
            case 0x1101: marks.append(a[0])
            case 0x1201: jump = a[0]
            case 0x1051: frame.cues.append(.chooseSlot(a[0]))
            case 0x0080: frame.cues.append(.emptySlot)
            case 0x2002:
                frame.cues.append(.colors(outline: UInt8(a[0] & 0xF), fill: UInt8(a[1] & 0xF)))
            case 0x4004: frame.cues.append(.clip(x1: a[0], y1: a[1], x2: a[2], y2: a[3]))
            case 0x4204: frame.cues.append(.keep(x: a[0], y: a[1], width: a[2], height: a[3]))
            case 0xA054: frame.cues.append(.remember(x: a[0], y: a[1], width: a[2], height: a[3]))
            case 0xA064: frame.cues.append(.putBack(x: a[0], y: a[1], width: a[2], height: a[3]))
            case 0xA002: frame.cues.append(.dot(x: a[0], y: a[1]))
            case 0xA0A4: frame.cues.append(.line(x1: a[0], y1: a[1], x2: a[2], y2: a[3]))
            case 0xA104: frame.cues.append(.box(x: a[0], y: a[1], width: a[2], height: a[3]))
            case 0xA404: frame.cues.append(.oval(x: a[0], y: a[1], width: a[2], height: a[3]))
            case 0xA504, 0xA524:
                frame.cues.append(.sprite(x: a[0], y: a[1], number: a[2], slot: a[3], mirrored: word == 0xA524))
            case 0xC051: frame.cues.append(.sound(a[0]))
            default: break // Known to have no visible effect, or harmless to leave out.
            }
        }
    }
}
