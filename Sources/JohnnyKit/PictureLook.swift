//
//  Johnny Castaway — the ways the picture can look. All start from the
//  original artwork.
//

import Foundation
import Metal

public enum PictureLook: String, CaseIterable, Sendable {
    /// The pixels as they were drawn in 1992.
    case original
    /// Dithered areas become the shade in between.
    case smoothColors
    /// Also turns stairs into slanted edges, with every line as thick as drawn.
    case crispEdges
    /// The same with longer and rounder curves.
    case roundEdges
    /// The original pixels on a monitor of the time.
    case oldMonitor

    public var title: String {
        switch self {
        case .original: return "Original"
        case .smoothColors: return "Smooth Colors"
        case .crispEdges: return "Crisp Edges"
        case .roundEdges: return "Round Edges"
        case .oldMonitor: return "Old Monitor"
        }
    }

    public var summary: String {
        switch self {
        case .original: return "The pixels of 1992"
        case .smoothColors: return "Blends the dot patterns"
        case .crispEdges: return "Smooth colors, slanted edges"
        case .roundEdges: return "Smooth colors, soft curves"
        case .oldMonitor: return "Scan lines and a soft glow"
        }
    }

    var blendsDithering: Bool { self != .original && self != .oldMonitor }
    var needsMetal: Bool { self != .original && self != .smoothColors }

    /// Those this device can show.
    public static let available: [PictureLook] = {
        let hasMetal = MTLCreateSystemDefaultDevice() != nil
        return allCases.filter { hasMetal || !$0.needsMetal }
    }()

    /// The next one in the menu, and after the last the first.
    public var next: PictureLook {
        let all = Self.available
        return all[((all.firstIndex(of: self) ?? -1) + 1) % all.count]
    }

    // MARK: - The saved choice

    static let key = "look"
    /// Version 0.4.1 had only a switch for smooth colors.
    static let oldKey = "smoothColors"
    public static let allKeys = [key, oldKey]

    public static func saved(in defaults: UserDefaults) -> PictureLook {
        if let look = defaults.string(forKey: key).flatMap(PictureLook.init), available.contains(look) { return look }
        return defaults.bool(forKey: oldKey) ? .smoothColors : .original
    }

    public func save(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.key)
    }
}
