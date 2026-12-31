import Foundation

/// Johnny in one picture of a walk.
struct Pose: Equatable, Sendable {
    let sprite: Int
    let mirrored: Bool
    /// The point under his feet, at the island's standard place.
    let feet: Point
}

/// Works out Johnny's walks between places, and draws him.
struct Walker {
    static let sheetName = "JOHNWALK.BMP"
    /// How long each picture of a walk stays.
    static let ticksPerPose = 7
    /// Feet above this line are behind the tree.
    private static let treeLine = 293

    private struct Gait {
        /// The pictures in order, with how far each step moves him.
        let steps: [(sprite: Int, distance: Double)]
        let standing: Int
        /// Whether the walking pictures are mirrored.
        let mirrored: Bool
        /// The standing picture can need the opposite of the walking ones.
        var standsMirrored: Bool?
        /// Whether distances are down the picture or across it.
        var isUpright = false
    }

    private static func gait(_ facing: Facing) -> Gait {
        typealias Steps = [(sprite: Int, distance: Double)]
        let across: Steps = [(1, 5), (2, 9), (3, 8), (4, 7), (5, 8), (6, 10), (7, 7), (8, 6)]
        let away: Steps = [(11, 7), (19, 7), (20, 9), (21, 4), (22, 5), (23, 6)]
        let toward: Steps = [(24, 2), (25, 5), (26, 7), (27, 3), (28, 7), (29, 8)]
        switch facing {
        case .east: return Gait(steps: across, standing: 0, mirrored: false)
        case .west: return Gait(steps: across, standing: 0, mirrored: true)
        case .northwest: return Gait(steps: away, standing: 18, mirrored: false)
        case .northeast: return Gait(steps: away, standing: 18, mirrored: true)
        case .southwest: return Gait(steps: toward, standing: 17, mirrored: false, standsMirrored: true)
        case .southeast: return Gait(steps: toward, standing: 17, mirrored: true, standsMirrored: false)
        case .north:
            return Gait(steps: [32, 14, 30, 31].map { ($0, 2) }, standing: 15, mirrored: false, isUpright: true)
        case .south:
            return Gait(steps: [33, 34, 35].map { ($0, 2) }, standing: 16, mirrored: false, isUpright: true)
        }
    }

    // MARK: Planning

    static func standing(_ facing: Facing, at feet: Point) -> Pose {
        let gait = gait(facing)
        return Pose(sprite: gait.standing, mirrored: gait.standsMirrored ?? gait.mirrored, feet: feet)
    }

    /// - Parameters:
    ///   - facing: which way he faces now, or nil if that isn't known.
    ///   - final: which way he should face when he's there, or nil for any.
    ///   - feet: where he stands at each place.
    /// - Returns: the poses, and the way he faces at the end.
    static func walk(
        along route: [Place], facing: Facing?, final: Facing? = nil, feet: (Place) -> Point = \.feet, dice: inout Dice
    ) -> (poses: [Pose], facing: Facing?) {
        var poses: [Pose] = []
        var facing = facing

        func turn(to goal: Facing, at feet: Point, dice: inout Dice) {
            defer { facing = goal }
            guard let from = facing else { return }
            var turn = from.turn(to: goal)
            if turn == 4, dice.oneIn(2) { turn = -4 }
            let way = turn.signum()
            for eighth in stride(from: way, to: turn, by: way == 0 ? 1 : way) {
                poses.append(standing(from.turned(by: eighth), at: feet))
            }
        }

        for (from, to) in zip(route, route.dropFirst()) {
            let start = feet(from), goal = feet(to)
            let heading = Facing(from: start, to: goal)
            turn(to: heading, at: start, dice: &dice)
            poses += steps(from: start, to: goal, gait: gait(heading))
        }
        if let final, let last = route.last {
            turn(to: final, at: feet(last), dice: &dice)
            poses.append(standing(final, at: feet(last)))
        }
        return (poses, facing)
    }

    /// Uneven steps in a straight line that end exactly on the goal.
    private static func steps(from start: Point, to goal: Point, gait: Gait) -> [Pose] {
        let across = Double(goal.x - start.x), down = Double(goal.y - start.y)
        let distance = max(1, abs(gait.isUpright ? down : across))

        var reached: [Double] = []
        var total = 0.0
        while true {
            let next = total + gait.steps[reached.count % gait.steps.count].distance
            // Stop where the run of steps is nearest to the real distance.
            if !reached.isEmpty, abs(next - distance) >= abs(total - distance) { break }
            total = next
            reached.append(total)
        }
        return reached.enumerated().map { index, sum in
            Pose(
                sprite: gait.steps[index % gait.steps.count].sprite, mirrored: gait.mirrored,
                feet: Point(x: start.x + Int((across * sum / total).rounded()),
                            y: start.y + Int((down * sum / total).rounded())))
        }
    }

    // MARK: Drawing

    /// Draws him, and the trunk again if he's behind it.
    static func draw(_ pose: Pose, sheet: SpriteSheet, on stage: inout Stage) {
        guard let scenery = stage.scenery, let size = sheet[pose.sprite] else { return }
        let corner = Point(x: pose.feet.x - size.width / 2, y: pose.feet.y - size.height)
        stage.draw(.sprite(sheet, number: pose.sprite, at: corner + scenery.setting.offset,
                           mirrored: pose.mirrored, clip: Canvas.area))
        let overlap = Area(x: corner.x, y: corner.y, width: size.width, height: size.height)
            .intersection(scenery.trunkArea)
        if pose.feet.y < treeLine, !overlap.isEmpty { stage.draw(scenery.trunkStroke) }
    }
}
