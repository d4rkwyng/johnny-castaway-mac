import Foundation

/// A section of one of the animation scripts a scene uses.
struct SectionRef: Hashable, Sendable {
    /// Which animation script, by the scene file's own numbering.
    let slot: Int
    let section: Int
}

/// A scene script: numbered parts, each a list of rules about which animation
/// sections to run.
struct Screenplay: Sendable {
    enum Test: Equatable, Sendable {
        case neverStarted(SectionRef)
        case justFinished(SectionRef)
        case notRunning(SectionRef)
        case running(SectionRef)
    }

    enum Joint: Equatable, Sendable { case and, or }

    /// Tests joined by and/or, read from left to right.
    struct Condition: Equatable, Sendable {
        var first: Test
        var more: [Further] = []

        struct Further: Equatable, Sendable {
            let joint: Joint
            let test: Test
        }
    }

    enum Length: Equatable, Sendable {
        case times(Int)
        case ticks(Int)
    }

    enum Action: Equatable, Sendable {
        case start(SectionRef, Length)
        case stop(SectionRef)
        case bringToFront(SectionRef)
        case endPart(Int)
        case endThisPart
        case startPart(Int)
        case nothing
    }

    struct Option: Equatable, Sendable {
        let action: Action
        let weight: Int
    }

    indirect enum Step: Equatable, Sendable {
        case act(Action)
        case chooseOne([Option])
        case when(Condition, [Step])
        case waitWhileRunning(SectionRef)
    }

    struct Part: Sendable {
        let number: Int
        let steps: [Step]
    }

    let name: String
    /// Animation script file names by slot, in the order listed.
    let reels: [(slot: Int, name: String)]
    let parts: [Part]
    let titles: [Int: String]

    func part(_ number: Int) -> Part? { parts.first { $0.number == number } }
}

// MARK: - Reading

extension Screenplay {
    init(entry: ChunkedEntry) throws {
        let group = try entry.container("ADS")
        let reels = try group.numberedTexts("RES").map { (slot: $0.number, name: $0.text.uppercased()) }
        let titles = try group.numberedTexts("TAG")
        try self.init(
            name: entry.name, reels: reels, script: group.unpacked("SCR"),
            titles: Dictionary(titles.map { ($0.number, $0.text) }, uniquingKeysWith: { first, _ in first }))
    }

    init(name: String, reels: [(slot: Int, name: String)], script: [UInt8], titles: [Int: String]) throws {
        self.name = name
        self.reels = reels
        self.titles = titles
        var parser = Parser(name: name, reader: ByteReader(script))
        parts = try parser.parts()
    }

    private struct Parser {
        static let deepest = 16
        static let partEnd = 0xFFFF

        let name: String
        var reader: ByteReader
        var pushedBack: Int?

        func damaged(_ reason: String) -> GameFileError { .damaged(entry: name, reason: reason) }

        mutating func word() throws -> Int {
            if let word = pushedBack {
                pushedBack = nil
                return word
            }
            do { return Int(try reader.word()) } catch { throw damaged("has a script that ends too early") }
        }

        mutating func number() throws -> Int { Int(Int16(truncatingIfNeeded: try word())) }

        mutating func section() throws -> SectionRef {
            SectionRef(slot: try number(), section: try number())
        }

        mutating func parts() throws -> [Part] {
            var parts: [Part] = []
            while !reader.isAtEnd {
                let number = try number()
                parts.append(Part(number: number, steps: try steps(endingWith: Self.partEnd, depth: 0)))
            }
            return parts
        }

        mutating func steps(endingWith end: Int, depth: Int) throws -> [Step] {
            guard depth < Self.deepest else { throw damaged("has rules nested too deeply") }
            var steps: [Step] = []
            while true {
                let word = try word()
                if word == end { return steps }
                if let test = try test(word) {
                    let condition = try condition(startingWith: test)
                    steps.append(.when(condition, try self.steps(endingWith: 0x1510, depth: depth + 1)))
                } else if word == 0x1070 {
                    let ref = try section()
                    guard try self.word() == 0x1520 else { throw damaged("has an unreadable wait") }
                    steps.append(.waitWhileRunning(ref))
                } else if word == 0x3010 {
                    steps.append(.chooseOne(try options()))
                } else if let option = try action(word) {
                    steps.append(.act(option.action))
                } else {
                    throw damaged("has an unknown instruction \(String(word, radix: 16))")
                }
            }
        }

        mutating func condition(startingWith test: Test) throws -> Condition {
            var condition = Condition(first: test)
            while true {
                let word = try word()
                let joint: Joint
                switch word {
                case 0x1420: joint = .and
                case 0x1430: joint = .or
                default:
                    pushedBack = word
                    return condition
                }
                guard let next = try self.test(try self.word()) else { throw damaged("has an incomplete condition") }
                condition.more.append(.init(joint: joint, test: next))
            }
        }

        mutating func options() throws -> [Option] {
            var options: [Option] = []
            while true {
                let word = try word()
                if word == 0x30FF { return options }
                guard let option = try action(word) else { throw damaged("has an unreadable random choice") }
                options.append(option)
            }
        }

        mutating func test(_ word: Int) throws -> Test? {
            switch word {
            case 0x1330: return .neverStarted(try section())
            case 0x1350: return .justFinished(try section())
            case 0x1360: return .notRunning(try section())
            case 0x1370: return .running(try section())
            default: return nil
            }
        }

        mutating func action(_ word: Int) throws -> Option? {
            switch word {
            case 0x2005:
                let ref = try section()
                let amount = try number()
                let length: Length = amount < 0 ? .ticks(-amount) : .times(max(1, amount))
                return Option(action: .start(ref, length), weight: max(0, try number()))
            case 0x2010:
                return Option(action: .stop(try section()), weight: max(0, try number()))
            case 0x3020:
                return Option(action: .nothing, weight: max(0, try number()))
            case 0x4000:
                return Option(action: .bringToFront(try section()), weight: max(0, try number()))
            case 0xF010:
                let part = try number()
                return Option(action: part == -1 ? .endThisPart : .endPart(part), weight: 1)
            case 0xF200:
                return Option(action: .startPart(try number()), weight: 1)
            default:
                return nil
            }
        }
    }
}
