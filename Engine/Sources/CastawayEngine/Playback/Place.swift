import Foundation

/// The eight ways Johnny can face, clockwise.
enum Facing: Int, CaseIterable, Sendable {
    case north, northeast, east, southeast, south, southwest, west, northwest

    func turned(by eighths: Int) -> Facing { Facing(rawValue: ((rawValue + eighths) % 8 + 8) % 8)! }

    /// Eighths of a turn to another way, the shorter way round: −3 to 4.
    func turn(to other: Facing) -> Int {
        let clockwise = (other.rawValue - rawValue + 8) % 8
        return clockwise > 4 ? clockwise - 8 : clockwise
    }

    /// The way to face for going from one point to another.
    ///
    /// The pictures show the beach at a low angle, so going "into" the picture
    /// covers few lines. Lines count double to make up for that.
    init(from: Point, to: Point) {
        let angle = atan2(Double(to.x - from.x), Double(from.y - to.y) * 2)
        let eighth = Int((angle / (.pi / 4)).rounded())
        self = Facing.north.turned(by: eighth)
    }
}

/// The spots where scenes begin and end, and where Johnny can wait.
enum Place: String, CaseIterable, Sendable {
    /// Front left.
    case a
    /// Front, right of the middle.
    case b
    /// The right end.
    case c
    /// Just right of the trunk, behind it.
    case d
    /// Just left of the trunk, behind it.
    case e
    /// In front of the trunk.
    case f

    /// The point under his feet, at the island's standard place.
    var feet: Point {
        switch self {
        case .a: return Point(x: 314, y: 317)
        case .b: return Point(x: 470, y: 332)
        case .c: return Point(x: 541, y: 306)
        case .d: return Point(x: 495, y: 292)
        case .e: return Point(x: 410, y: 287)
        case .f: return Point(x: 450, y: 302)
        }
    }

    /// The same on our own island. A crab is wider than Johnny, and at Johnny's
    /// place it would stand half behind the trunk and then walk out through it.
    var crabFeet: Point { self == .d ? Point(x: 514, y: 292) : feet }

    struct Wait: Sendable {
        let id: SceneID
        /// nil for a turn at the telescope, which runs to its own end.
        let facing: Facing?

        init(_ part: Int, _ facing: Facing?) {
            id = SceneID("STAND", part)
            self.facing = facing
        }
    }

    var waits: [Wait] {
        switch self {
        case .a: return [Wait(1, .southwest), Wait(2, .west), Wait(3, .northwest), Wait(15, nil)]
        case .b: return [Wait(4, .southwest), Wait(5, .south), Wait(6, .southeast)]
        case .c: return [Wait(7, .northeast), Wait(8, .east), Wait(16, nil)]
        case .d: return [Wait(9, .northwest), Wait(10, .northeast)]
        case .e: return [Wait(11, .northwest)]
        case .f: return [Wait(12, .south)]
        }
    }

    /// Straight lines over clear ground.
    private static let links: [(Place, Place)] = [
        (.a, .e), (.d, .c), (.d, .f), (.f, .c), (.f, .b), (.b, .c), (.a, .f), (.a, .b), (.e, .d),
    ]

    var neighbors: [Place] {
        Self.links.compactMap { link in
            link.0 == self ? link.1 : link.1 == self ? link.0 : nil
        }
    }

    private func distance(to other: Place) -> Double {
        hypot(Double(feet.x - other.feet.x), Double(feet.y - other.feet.y))
    }

    /// Every way to another place that passes no place twice, shortest first.
    func routes(to goal: Place) -> [(places: [Place], length: Double)] {
        func extend(_ route: [Place], _ length: Double) -> [(places: [Place], length: Double)] {
            let last = route[route.count - 1]
            if last == goal { return [(route, length)] }
            return last.neighbors.filter { !route.contains($0) }.flatMap {
                extend(route + [$0], length + last.distance(to: $0))
            }
        }
        return extend([self], 0).sorted { $0.length < $1.length }
    }

    /// Mostly the shortest way, and now and then the next best if it's not much
    /// of a detour.
    func route(to goal: Place, dice: inout Dice) -> [Place] {
        let routes = routes(to: goal)
        if routes.count > 1, routes[1].length < routes[0].length * 1.4, dice.oneIn(4) { return routes[1].places }
        return routes[0].places
    }
}
