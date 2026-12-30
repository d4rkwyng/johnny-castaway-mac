/// A way for the picture to go black, seen in recordings of the original.
enum Wipe: CaseIterable, Sendable {
    /// A circle that grows from the middle.
    case circle
    /// A rectangle that grows from the middle.
    case box
    /// From the right edge to the left.
    case sideways
    /// Four steps like a staircase, from the bottom right corner.
    case stairs

    enum Shape {
        case box(Area)
        case oval(Area)
    }

    /// How many updates it takes. The circle is the slow one.
    var updates: Int { self == .circle ? 6 : 2 }

    /// What is black when a share of the wipe, from 0 to 1, is done.
    func shapes(share: Double) -> [Shape] {
        let share = min(max(share, 0), 1)
        let width = Canvas.width, height = Canvas.height
        func part(_ whole: Int, _ share: Double) -> Int { Int((Double(whole) * share).rounded(.up)) }

        switch self {
        case .circle:
            // Half the diagonal of the picture, and a little more.
            let radius = part(402, share)
            return [.oval(Area(x: width / 2 - radius, y: height / 2 - radius, width: 2 * radius, height: 2 * radius))]
        case .box:
            let across = part(width / 2, share), down = part(height / 2, share)
            return [.box(Area(x: width / 2 - across, y: height / 2 - down, width: 2 * across, height: 2 * down))]
        case .sideways:
            let across = part(width, share)
            return [.box(Area(x: width - across, y: 0, width: across, height: height))]
        case .stairs:
            let steps = 4
            return (0..<steps).compactMap { step in
                // Each step is a quarter of the way ahead of the one above it.
                let across = part(width, min(1, share * 1.75 - Double(step) / 4))
                guard across > 0 else { return nil }
                return .box(Area(
                    x: width - across, y: height - (step + 1) * height / steps, width: across, height: height / steps))
            }
        }
    }
}
