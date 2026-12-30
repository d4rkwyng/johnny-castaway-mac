import Foundation

/// Plays one part of a scene script to its end.
struct ScenePlayer {
    private struct ActivePart {
        let part: Screenplay.Part
        /// The way to the wait this part is paused at: a step, then a step
        /// inside that one, and so on. Empty to begin at the top.
        var pausedAt: [Int] = []
        var hasEnded = false
    }

    private let screenplay: Screenplay
    private let files: GameFiles
    private let origin: Point

    private var parts: [ActivePart] = []
    private var running: [SectionRef: SectionPlayer] = [:]
    /// Sections that were cut short. They carry on from there if started again.
    private var interrupted: [SectionRef: SectionPlayer] = [:]
    private var sprites: [Int: LoadedSprites] = [:]
    private var started: Set<SectionRef> = []
    private var finished: Set<SectionRef> = []
    private var movedToFront: [SectionRef: Int] = [:]
    private let slotOrder: [Int: Int]

    /// - Parameter origin: how far the picture is from where the scripts assume it.
    init?(files: GameFiles, screenplay: Screenplay, part: Int, origin: Point) {
        guard let first = screenplay.part(part) else { return nil }
        self.files = files
        self.screenplay = screenplay
        self.origin = origin
        slotOrder = Dictionary(
            screenplay.reels.enumerated().map { ($1.slot, $0) }, uniquingKeysWith: { first, _ in first })
        parts = [ActivePart(part: first)]
    }

    /// True once no rules are left and nothing but standing pictures runs.
    var isOver: Bool { parts.isEmpty && running.values.allSatisfy(\.isHoldingStill) }

    /// True when nothing is moving, though rules may still be waiting.
    var isIdle: Bool { finished.isEmpty && running.values.allSatisfy(\.isHoldingStill) }

    func isRunning(_ ref: SectionRef) -> Bool { running[ref] != nil }

    /// True when all that runs is Johnny just standing there. Those sections
    /// have "st" as a word in their names.
    var isStandingPlainly: Bool {
        !running.isEmpty && running.keys.allSatisfy { ref in
            let title = reelName(ref.slot).flatMap { files.reel($0)?.titles[ref.section] } ?? ""
            return title.lowercased().split(separator: " ").contains("st")
        }
    }

    private func reelName(_ slot: Int) -> String? { screenplay.reels.first { $0.slot == slot }?.name }

    // MARK: Rules

    mutating func applyRules(time: Timebase, dice: inout Dice) {
        let finishedBefore = finished
        // Parts can be added while this runs, and those get their turn too.
        var index = 0
        while index < parts.count {
            if !parts[index].hasEnded { runPart(index, time: time, dice: &dice) }
            index += 1
        }
        parts.removeAll(where: \.hasEnded)
        finished.subtract(finishedBefore)
    }

    private mutating func runPart(_ index: Int, time: Timebase, dice: inout Dice) {
        let position = parts[index].pausedAt
        // After a wait only the block with the wait is finished. The rules after
        // it have their turn at the next update, with all the others.
        let steps = parts[index].part.steps.prefix(position.first.map { $0 + 1 } ?? .max)
        parts[index].pausedAt = perform(
            Array(steps), from: position[...], part: index, time: time, dice: &dice) ?? []
    }

    /// Works through a list of steps.
    ///
    /// - Parameter position: where to begin, in the form of `pausedAt`.
    /// - Returns: where the part has to pause, or nil if it got to the end.
    private mutating func perform(
        _ steps: [Screenplay.Step], from position: ArraySlice<Int>, part: Int, time: Timebase, dice: inout Dice
    ) -> [Int]? {
        let first = position.first ?? 0
        for index in first..<max(first, steps.count) {
            let inside = index == first ? position.dropFirst() : []
            switch steps[index] {
            case .act(let action):
                perform(action, part: part, time: time)
            case .chooseOne(let options):
                if let option = dice.pick(options, weight: \.weight) { perform(option.action, part: part, time: time) }
            case .when(let condition, let inner):
                // A block that was paused goes on without testing again.
                guard !inside.isEmpty || holds(condition) else { continue }
                if let pause = perform(inner, from: inside, part: part, time: time, dice: &dice) {
                    return [index] + pause
                }
            case .waitWhileRunning(let ref):
                if isRunning(ref) { return [index] }
            }
            if parts[part].hasEnded { return nil }
        }
        return nil
    }

    private mutating func perform(_ action: Screenplay.Action, part: Int, time: Timebase) {
        switch action {
        case .nothing:
            break
        case .start(let ref, let length):
            if running[ref] != nil {
                running[ref]?.extend(length, tick: time.tick)
            } else {
                started.insert(ref)
                finished.remove(ref)
                if var section = interrupted.removeValue(forKey: ref) {
                    section.extend(length, tick: time.tick)
                    running[ref] = section
                    return
                }
                guard let name = reelName(ref.slot), let reel = files.reel(name) else { return }
                running[ref] = SectionPlayer(reel: reel, section: ref.section, length: length, tick: time.tick)
            }
        case .stop(let ref):
            if let section = running.removeValue(forKey: ref) { interrupted[ref] = section }
            finished.remove(ref)
        case .bringToFront(let ref):
            movedToFront[ref] = (movedToFront.values.max() ?? 0) + 1
        case .endThisPart:
            parts[part].hasEnded = true
        case .endPart(let number):
            for index in parts.indices where parts[index].part.number == number { parts[index].hasEnded = true }
        case .startPart(let number):
            guard !parts.contains(where: { $0.part.number == number && !$0.hasEnded }),
                  let new = screenplay.part(number) else { return }
            parts.append(ActivePart(part: new))
        }
    }

    private func holds(_ condition: Screenplay.Condition) -> Bool {
        condition.more.reduce(holds(condition.first)) { soFar, next in
            next.joint == .and ? soFar && holds(next.test) : soFar || holds(next.test)
        }
    }

    private func holds(_ test: Screenplay.Test) -> Bool {
        switch test {
        case .neverStarted(let ref): return !started.contains(ref)
        case .justFinished(let ref): return finished.contains(ref)
        case .running(let ref): return isRunning(ref)
        case .notRunning(let ref): return !isRunning(ref)
        }
    }

    // MARK: Pictures

    /// Shows every running section, then moves on those whose time is up.
    mutating func show(on stage: inout Stage, time: Timebase, dice: inout Dice, sounds: inout [Int]) {
        for ref in running.keys.sorted(by: isDrawnBefore) {
            running[ref]?.show(
                on: &stage, origin: origin, sprites: &sprites[ref.slot, default: LoadedSprites()],
                files: files, time: time, dice: &dice, sounds: &sounds)
            switch running[ref]?.moveOn(time: time) {
            case .goesOn, nil:
                break
            case .playedOut:
                running[ref] = nil
                finished.insert(ref)
            case .timeRanOut:
                interrupted[ref] = running.removeValue(forKey: ref)
                finished.insert(ref)
            }
        }
    }

    private func isDrawnBefore(_ a: SectionRef, _ b: SectionRef) -> Bool {
        drawingRank(a).lexicographicallyPrecedes(drawingRank(b))
    }

    private func drawingRank(_ ref: SectionRef) -> [Int] {
        let order = reelName(ref.slot).flatMap { files.reel($0)?.order(of: ref.section) } ?? 0
        return [movedToFront[ref] ?? 0, slotOrder[ref.slot] ?? 0, order, ref.section]
    }
}
