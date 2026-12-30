#!/usr/bin/swift
//
//  Johnny Castaway for macOS — app icon generator
//
//  Draws an original cartoon of the island at night (no Sierra/Dynamix
//  artwork — game assets must never ship with the repo) and emits an .icns.
//
//  usage: swift Scripts/make-icon.swift <output.icns> [--preview <png>]
//         swift Scripts/make-icon.swift --ios <Assets.xcassets>
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha)
}

/// Fills `rect` with a gradient that runs from its minY to its maxY.
func verticalGradient(_ ctx: CGContext, in rect: CGRect, from: UInt32, to: UInt32) {
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
        colors: [rgb(from), rgb(to)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.clip(to: rect)
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.midX, y: rect.minY),
        end: CGPoint(x: rect.midX, y: rect.maxY),
        options: [])
    ctx.restoreGState()
}

func fillCircle(_ ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ hex: UInt32) {
    ctx.setFillColor(rgb(hex))
    ctx.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
}

func fill(_ ctx: CGContext, _ path: CGPath, _ hex: UInt32) {
    ctx.setFillColor(rgb(hex))
    ctx.addPath(path)
    ctx.fillPath()
}

func fill(_ ctx: CGContext, _ points: [CGPoint], _ hex: UInt32) {
    ctx.setFillColor(rgb(hex))
    ctx.addLines(between: points)
    ctx.closePath()
    ctx.fillPath()
}

/// A closed shape: a start point, then cubic curves (6 numbers each) or
/// straight lines (2 numbers each).
func shape(_ x: CGFloat, _ y: CGFloat, _ segments: [[CGFloat]]) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: y))
    for s in segments {
        if s.count == 2 {
            path.addLine(to: CGPoint(x: s[0], y: s[1]))
        } else {
            path.addCurve(
                to: CGPoint(x: s[4], y: s[5]),
                control1: CGPoint(x: s[0], y: s[1]), control2: CGPoint(x: s[2], y: s[3]))
        }
    }
    path.closeSubpath()
    return path
}

/// A quadratic curve that leaves and the trunk are built around.
struct Spine {
    var a: CGPoint, b: CGPoint, c: CGPoint

    func point(_ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(
            x: u * u * a.x + 2 * u * t * b.x + t * t * c.x,
            y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
    }

    /// The point at `t`, moved `distance` at right angles to the curve.
    func offset(_ t: CGFloat, by distance: CGFloat) -> CGPoint {
        let dx = 2 * (1 - t) * (b.x - a.x) + 2 * t * (c.x - b.x)
        let dy = 2 * (1 - t) * (b.y - a.y) + 2 * t * (c.y - b.y)
        let length = max(hypot(dx, dy), 0.001)
        let p = point(t)
        return CGPoint(x: p.x - dy / length * distance, y: p.y + dx / length * distance)
    }
}

/// One palm leaf: a lit upper half, a shaded lower half with a notched
/// edge, and a rib that thins out toward the tip.
func leaf(_ ctx: CGContext, _ spine: Spine, width: CGFloat,
          light: UInt32, dark: UInt32, rib: UInt32) {
    let side: CGFloat = spine.c.x >= spine.a.x ? 1 : -1
    let steps = (0...80).map { CGFloat($0) / 80 }
    func bulge(_ t: CGFloat) -> CGFloat {
        pow(max(0, sin(.pi * pow(min(1, t * 0.93 + 0.07), 0.8))), 0.75) * width
    }
    let middle = steps.reversed().map { spine.point($0) }
    let upper = steps.map { spine.offset($0, by: -side * bulge($0) * 0.72) }
    let lower = steps.map { t -> CGPoint in
        let notch = t > 0.12 ? 0.3 * (1 - (t * 6).truncatingRemainder(dividingBy: 1)) : 0
        return spine.offset(t, by: side * bulge(t) * (1 - notch))
    }
    fill(ctx, upper + middle, light)
    fill(ctx, lower + middle, dark)
    fill(ctx, steps.map { spine.offset($0, by: 6 * (1 - $0) + 1.5) }
        + steps.reversed().map { spine.offset($0, by: -6 * (1 - $0) - 1.5) }, rib)
}

/// The macOS app-icon squircle: a rounded rect whose corners are n=3
/// superellipse quarters. Tahoe only displays legacy icns artwork as-is
/// when its silhouette matches this shape (circular corners get the
/// shrunk-on-a-white-plate "legacy" treatment), so match it exactly.
func squirclePath(in rect: CGRect, cornerBox k: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let steps = 48
    // Quarter superellipse u^3 + v^3 = 1 traced into each corner box.
    func corner(_ cx: CGFloat, _ cy: CGFloat, _ sx: CGFloat, _ sy: CGFloat,
                swapped: Bool) -> [CGPoint] {
        (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps) * .pi / 2
            var u = pow(cos(t), 2.0 / 3.0)
            var v = pow(sin(t), 2.0 / 3.0)
            if swapped { swap(&u, &v) }
            return CGPoint(x: cx + sx * k * (1 - u), y: cy + sy * k * (1 - v))
        }
    }
    // Clockwise from the left end of the top edge, one continuous subpath.
    path.move(to: CGPoint(x: rect.minX + k, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.maxX - k, y: rect.maxY))
    for p in corner(rect.maxX, rect.maxY, -1, -1, swapped: true) { path.addLine(to: p) }
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + k))
    for p in corner(rect.maxX, rect.minY, -1, 1, swapped: false) { path.addLine(to: p) }
    path.addLine(to: CGPoint(x: rect.minX + k, y: rect.minY))
    for p in corner(rect.minX, rect.minY, 1, 1, swapped: true) { path.addLine(to: p) }
    path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - k))
    for p in corner(rect.minX, rect.maxY, 1, -1, swapped: false) { path.addLine(to: p) }
    path.closeSubpath()
    return path
}

/// Draws the full icon into a 1024x1024 coordinate space.
/// `fullBleed` fills the square: iOS rounds the corners itself.
func drawIcon(_ ctx: CGContext, pixels: Int, fullBleed: Bool = false) {
    let s = CGFloat(pixels) / 1024
    ctx.scaleBy(x: s, y: s)

    // Geometry measured off a known-good icon on macOS 26.
    let plate = fullBleed
        ? CGRect(x: 0, y: 0, width: 1024, height: 1024)
        : CGRect(x: 97, y: 97, width: 830, height: 830)
    let squircle = squirclePath(in: plate, cornerBox: 261)

    if !fullBleed {
        // Apple's template puts a soft drop shadow under the plate, and
        // Tahoe's legacy-icon check appears to expect it.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14,
                      color: rgb(0x000000, 0.30))
        ctx.addPath(squircle)
        ctx.setFillColor(rgb(0xFFFFFF))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(squircle)
        ctx.clip()
    }

    // The scene is drawn in 1024x1024 with y pointing down, scaled to the plate.
    ctx.translateBy(x: plate.minX, y: plate.maxY)
    ctx.scaleBy(x: plate.width / 1024, y: -plate.height / 1024)
    drawSky(ctx)
    ctx.translateBy(x: -8, y: 14)
    drawIsland(ctx)
    drawPalm(ctx)
}

/// Night sky, moon and dark sea. Fills the whole square so the silhouette
/// is exactly the squircle (gaps would re-trigger the legacy treatment).
func drawSky(_ ctx: CGContext) {
    verticalGradient(ctx, in: CGRect(x: 0, y: 0, width: 1024, height: 520),
                     from: 0x0B0F86, to: 0x2230D8)
    verticalGradient(ctx, in: CGRect(x: 0, y: 500, width: 1024, height: 524),
                     from: 0x0E1C8C, to: 0x060B4A)

    fillCircle(ctx, 176, 168, 92, 0xF6F7FF)
    for (x, y, r) in [(146, 146, 22), (200, 192, 28), (206, 128, 12), (136, 206, 13)]
        as [(CGFloat, CGFloat, CGFloat)] {
        fillCircle(ctx, x, y, r, 0xCDD3EC)
    }

    // Four-pointed stars
    for (x, y, r) in [(150, 440, 7), (60, 320, 8), (880, 120, 13), (690, 70, 8),
                      (945, 330, 9), (330, 60, 7)] as [(CGFloat, CGFloat, CGFloat)] {
        let center = CGPoint(x: x, y: y)
        let star = CGMutablePath()
        star.move(to: CGPoint(x: x, y: y - 2 * r))
        star.addQuadCurve(to: CGPoint(x: x + 2 * r, y: y), control: center)
        star.addQuadCurve(to: CGPoint(x: x, y: y + 2 * r), control: center)
        star.addQuadCurve(to: CGPoint(x: x - 2 * r, y: y), control: center)
        star.addQuadCurve(to: CGPoint(x: x, y: y - 2 * r), control: center)
        fill(ctx, star, 0xFFFFFF)
        fillCircle(ctx, x, y, r / 2, 0xFFFFFF)
    }

    // Moonlight on the water, wider as it gets closer
    for (y, x) in [
        (514, 164), (540, 159), (566, 171), (592, 161), (618, 157), (644, 172),
        (670, 194), (696, 189), (722, 188), (748, 164), (930, 190), (956, 189),
        (982, 189), (1008, 163)
    ] as [(CGFloat, CGFloat)] {
        let half = 50 + (y - 500) * 0.24
        let bulge = 11 + (y - 500) * 0.012
        let glint = CGMutablePath()
        glint.move(to: CGPoint(x: x - half, y: y))
        glint.addQuadCurve(to: CGPoint(x: x + half, y: y), control: CGPoint(x: x, y: y - bulge))
        glint.addQuadCurve(to: CGPoint(x: x - half, y: y), control: CGPoint(x: x, y: y + bulge))
        fill(ctx, glint, 0xE9EEFF)
    }
}

/// The sand, with two rings of foam around it.
func drawIsland(_ ctx: CGContext) {
    let water = shape(84, 836, [
        [84, 790, 220, 772, 330, 764], [800, 764],
        [900, 776, 952, 800, 952, 838], [952, 896, 780, 928, 540, 928],
        [280, 928, 84, 900, 84, 836]])
    for (width, color) in [(93, 0xDCE8FF), (67, 0x1430B4), (29, 0xDCE8FF), (3, 0x1430B4)]
        as [(CGFloat, UInt32)] {
        ctx.setStrokeColor(rgb(color))
        ctx.setLineWidth(width)
        ctx.addPath(water)
        ctx.strokePath()
        fill(ctx, water, 0x1430B4)
    }

    let sand = shape(112, 812, [
        [130, 770, 210, 752, 290, 728], [370, 700, 440, 664, 585, 662],
        [735, 660, 800, 706, 858, 756], [896, 786, 930, 800, 926, 826],
        [916, 872, 760, 902, 560, 904], [360, 906, 130, 890, 112, 812]])
    ctx.saveGState()
    ctx.addPath(sand)
    ctx.clip()
    ctx.setFillColor(rgb(0xFBE84A))
    ctx.fill(CGRect(x: 100, y: 650, width: 840, height: 270))
    fill(ctx, shape(100, 812, [  // shaded side
        [240, 800, 330, 838, 470, 846], [660, 858, 800, 838, 940, 800],
        [940, 920], [100, 920]]), 0xD9B92C)
    fill(ctx, shape(100, 838, [
        [240, 826, 330, 872, 470, 878], [660, 886, 800, 872, 940, 832],
        [940, 940], [100, 940]]), 0xA88A20)
    fill(ctx, shape(640, 716, [  // bright patch
        [720, 700, 800, 728, 828, 764], [800, 790, 700, 782, 664, 762],
        [640, 748, 620, 730, 640, 716]]), 0xFFFBC4)
    fill(ctx, shape(590, 728, [  // the palm's shadow
        [540, 712, 470, 716, 408, 738], [440, 742, 420, 756, 396, 768],
        [450, 764, 460, 774, 456, 792], [500, 772, 530, 776, 560, 790],
        [566, 772, 600, 770, 650, 776], [628, 760, 640, 752, 668, 742],
        [640, 730, 620, 730, 590, 728]]), 0xC3A02A)
    ctx.restoreGState()
}

func drawPalm(_ ctx: CGContext) {
    // Trunk: three tones across, dark rings up its length
    let trunk = Spine(a: CGPoint(x: 590, y: 742), b: CGPoint(x: 592, y: 520),
                      c: CGPoint(x: 548, y: 300))
    let steps = (0...60).map { CGFloat($0) / 60 }
    func edge(_ position: CGFloat) -> [CGPoint] {
        steps.map { t in
            let half = 50 - 20 * t + (t < 0.1 ? 18 * (1 - t / 0.1) : 0)
            let p = trunk.point(t)
            return CGPoint(x: p.x + half * position, y: p.y)
        }
    }
    fill(ctx, edge(-1) + edge(1).reversed(), 0xE8524A)
    fill(ctx, edge(0.25) + edge(1).reversed(), 0xB52A33)
    fill(ctx, edge(-1) + edge(-0.45).reversed(), 0xFF9C86)
    ctx.setStrokeColor(rgb(0x7A1522))
    for i in 1...10 {
        let t = CGFloat(i) / 11
        let p = trunk.point(t)
        let half = 53 - 20 * t
        ctx.setLineWidth(9 - 3 * t)
        ctx.move(to: CGPoint(x: p.x - half, y: p.y - 8))
        ctx.addQuadCurve(to: CGPoint(x: p.x + half, y: p.y - 8),
                         control: CGPoint(x: p.x, y: p.y + 20))
        ctx.strokePath()
    }

    // Crown, tipped slightly to the left
    let crown = CGPoint(x: 548, y: 262)
    ctx.saveGState()
    ctx.translateBy(x: crown.x, y: crown.y)
    ctx.rotate(by: -3 * .pi / 180)
    let heart = CGMutablePath()
    heart.move(to: CGPoint(x: -70, y: 60))
    heart.addQuadCurve(to: CGPoint(x: 0, y: -50), control: CGPoint(x: -60, y: -50))
    heart.addQuadCurve(to: CGPoint(x: 76, y: 66), control: CGPoint(x: 60, y: -50))
    heart.addQuadCurve(to: CGPoint(x: -70, y: 60), control: CGPoint(x: 0, y: 20))
    fill(ctx, heart, 0x0B6326)

    let tones: [(light: UInt32, dark: UInt32, rib: UInt32)] = [
        (0x5BEB3C, 0x1FB52B, 0xF3F65A), (0x35C936, 0x12902B, 0xA5EE48),
        (0x138A30, 0x0B6326, 0x2FB53A)]
    // Back to front: tip, bend, width, tone
    let leaves: [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Int)] = [
        (-215, 165, -190, -55, 58, 1), (215, 170, 195, -50, 58, 1),
        (-90, 215, -120, 40, 54, 2), (120, 215, 130, 40, 54, 2),
        (-375, 70, -215, -190, 88, 0), (375, 85, 225, -190, 88, 0),
        (-250, 190, -200, -150, 84, 1), (255, 200, 215, -150, 84, 1),
        (-120, 130, -125, -120, 62, 1), (165, 150, 150, -135, 66, 0),
        (28, 95, 8, -20, 40, 0)]
    for (tipX, tipY, bendX, bendY, width, tone) in leaves {
        leaf(ctx, Spine(a: CGPoint(x: 0, y: -45), b: CGPoint(x: bendX, y: bendY),
                        c: CGPoint(x: tipX, y: tipY)),
             width: width, light: tones[tone].light, dark: tones[tone].dark, rib: tones[tone].rib)
    }
    ctx.restoreGState()

    // Coconuts
    for (x, y) in [(520, 318), (580, 322)] as [(CGFloat, CGFloat)] {
        fillCircle(ctx, x, y, 30, 0x8F1622)
        fillCircle(ctx, x - 5, y - 6, 21.6, 0xD83A3A)
    }
}

func renderPNG(pixels: Int, to url: URL, fullBleed: Bool = false) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
        bytesPerRow: 0, space: space,
        bitmapInfo: (fullBleed ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
    else { throw NSError(domain: "make-icon", code: 1) }
    drawIcon(ctx, pixels: pixels, fullBleed: fullBleed)
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw NSError(domain: "make-icon", code: 2) }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "make-icon", code: 3)
    }
}

// MARK: - Main

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write(
        "usage: make-icon.swift <output.icns> [--preview <png>]\n".data(using: .utf8)!)
    exit(2)
}
if args[1] == "--ios", args.count >= 3 {
    let catalog = URL(fileURLWithPath: args[2])
    try renderPNG(pixels: 1024, to: catalog.appendingPathComponent(
        "AppIcon.appiconset/AppIcon-1024.png"), fullBleed: true)
    try renderPNG(pixels: 288, to: catalog.appendingPathComponent(
        "WelcomeIcon.imageset/WelcomeIcon.png"), fullBleed: true)
    print("wrote the iOS icons in \(catalog.path)")
    exit(0)
}
let icnsURL = URL(fileURLWithPath: args[1])

if let i = args.firstIndex(of: "--preview"), i + 1 < args.count {
    try renderPNG(pixels: 1024, to: URL(fileURLWithPath: args[i + 1]))
}

let tmp = FileManager.default.temporaryDirectory
    .appendingPathComponent("JohnnyIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
                        (256, 1), (256, 2), (512, 1), (512, 2)] {
    let suffix = scale == 2 ? "@2x" : ""
    try renderPNG(
        pixels: points * scale,
        to: tmp.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", tmp.path, "-o", icnsURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed\n".data(using: .utf8)!)
    exit(1)
}
print("wrote \(icnsURL.path)")
