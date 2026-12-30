#!/usr/bin/swift
//
//  Johnny Castaway for macOS — app icon generator
//
//  Draws original pixel art of the island (no Sierra/Dynamix artwork —
//  game assets must never ship with the repo) and emits an .icns.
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

/// The picture: 64x64 pixels, one letter per pixel.
let palette: [Character: UInt32] = [
    "a": 0x0000FF, "b": 0x54FCFC, "c": 0x0000A8, "d": 0x54FC54,
    "e": 0xFFFFFF, "f": 0x2FB52F, "g": 0xFFFF8C, "h": 0xB9AE3A,
    "i": 0x4C7CFF, "j": 0xFFFF55, "k": 0x157A28, "l": 0x6A18D8,
    "m": 0xE8483C, "n": 0x0C5A22, "o": 0x8C8A4A, "p": 0xB8231C,
    "q": 0x5A0A0A, "r": 0x8FB08A, "s": 0xC8281E, "t": 0x8A7F30,
    "u": 0xA81C1C, "v": 0x4A0606, "w": 0x3F8A48, "x": 0xFFB0A0,
    "y": 0x6E0A0A, "z": 0xD8281C, "A": 0xF0A070,
]

let pixelArt = """
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbdddddddddbbbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbbbbrbbfrfrbbbbdddddddddddddbbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbbbrfrfrfrfrfrbbdddddddddddddddbbbbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbbbfrfrfrfrfrfrbbbbdkkkdddddddddddddbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbbrfrfrfrfrdfdkfddkddkffffjjdddddddddbbbbbbbbbbb
    bbbbbbbbbbbbbbbbbrfrfrfpbfdddkdddfkfddkddffffjjdddddddbbbbbbbbbb
    bbbbbbbbbbbbbbbbrfrfrkppfddfkddjfdkfjjddkddffffjjjdddddbbbbbbbbb
    bbbbbbbbbbbbbbbrfrpwkpdfddfkpdjfdfkffjdddkfdffffkfjjddddbbbbbbbb
    bbbbbbbbbbbbbbrfrpwkpdfddfkpddjdfdkffjjddkkfdffffkfkjdddbbbbbbbb
    bbbbbbbbbbbbbrfrpwkpdfdkfkpddjdfdfkfffjdddkkfdffffkfkjjddbbbbbbb
    bbbbbbbbbbbbbfppwkpdfdkfkppddjfdfdkffffjdddfkfdffffkfkjddbbbbbbb
    bbbbbbbbbbbbfpkwkppfddfkfpdddjdfdfkffffjdddkfkfdffffkfkjddbbbbbb
    bbbbbbbbbbbfpkwkwpfddfkfppddjdfdfdkkfffjddddkfkdffffkbbkjdbbbbbb
    bbbbbbbbbbbrpwkwkpddfkfkpdddjfdfdfnnffffjdddkkfkdfffbbbfkjbbbbbb
    bbbbbbbbbbrpwbbbpdfdkfkfpdddjdfdfyynnfffjdddkfkfdffbbbbbbbjbbbbb
    ebebebebebpwkwebefdkfkfkpdddjfdyzzzynnnfjddddkfkfdfbebebefkbebeb
    bebebebebfpewkbebdkfkennnddjfdfzzzzynnffjdddnnbfkdfffebebefebebe
    ebebebebepkbebebddfkebnnnndjdfdyzzzynnfffjdnnnebfkdfebebebebebeb
    bebebebebkwebebefdkfkebnnndjfdfnyyyynnnffjddnebfkfdebebebebebebe
    aiaiaiaiaiaiaiaidkfiaianaddjdfnnaimmnnniajdiaiaiaidiaiaiaiaiaiai
    iaiaiaiaiaiaiaiadfiaiaiaiadjfaiaiaqqmniafjiaiaiaiakdfaiaiaiaiaia
    aiaiaiaiaiaiaiaffkfiaiaiaiajdfaiaimmqqaifjdiaiaiakfffiaiaiaiaiai
    iaiaiaiaiaiaiaidkfiaiaiaiadjfdiaiaxmmuiaifdaiaiaiakfiaiaiaiaiaia
    aaaaaaaaaaaaaaaaaaaaaaaaaadfdaaaaaqqmuuaafdaaaaaaaalalalalaaaaaa
    lalalalalalalaaaaaaaaaaaaaddaaaaaaxmqquaaaaaaaaalalalalalalalala
    alalalalalalalalalalaaaaaaaaaaaaaamxmuuaaaaaaaaaaaalalalalalalal
    aaaaaaaalalalalalaaaaaaaaaaaaaaaaaqqmuuaaaaaaaaaaaaaaaaaaaaaaaaa
    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaamxqqqaaaaaaaaaaaaaaaaaaaaaaaaa
    aaaaaaaaaaaaaaaaaaiaaaaaaaaaaaaaaaxmmmuaaaaaaaaaaaaaaaaaaaaaaaaa
    aiaiaaaaaaaaaaaiaiaiaiaiaiaaaaaaaaqqmmuaaaaaaaaaaaaaaaaaaaaaaaaa
    iaiaiaiaiaaaaaaaaaaaiaiaiaaaaaaaaaxmqqqaaaaaiaiaiaiaiaaaaaaaaaaa
    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaamxmmuuaaaaaaaiaiaiaiaiaaaaaaaa
    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaqqmmuuaaaaaaaaaaaaaaaalalaaaaa
    alalalaaaaaaaaaaaaaaaaaaaaaaaaaaaamxqqquaaaaaaaaaaaaalalalalalal
    lalalalalalalaaaaaaaaaaaaaaaaaaaaaxmmmuuaaaaaaaaaaaaaalalalalala
    alalalalalalaaaaaaaaaaaaaaaaaaaaaaqqqmuuaaaaaaaaaaaaaaaaaaaaalal
    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaxmmqqqaaaaaaaaaaaaaasssAaaaaaa
    aaaaaaaaaaaaaaaaaaaaaaaaaaaaggggggmxmmuueggggaaaaaasssssvvaaaaaa
    aaaaaaaaaaaaaalalalaaaaaggggggggggqqqqqqgegegeggssssvvvvaassAaaa
    aaaaaaaaaaalalalalalaggggohohohgggmxmmuuegegegegegvvaassssvvvaaa
    aaaaaaaaaaaaaaaalalgggggggohohohohxmmmuuohoheeeegegessvvvvaaasAa
    aaaaaaaaaaaaaaaahjhjhggohohohohohohohohohoheeeeeeeegevsaassssvva
    aaaaaaaaggggggghjhjhjhjgggohohohohohohohohohoeeeeeeegesssvvvvsaa
    aaaaaggggggggggggjhjhjhjhohogggohoggeohoeeeeeeeeeeeeegevvsaaaaaa
    aaagggggggggggggggggjhjhjhjgggggoggggegegegeeeeeeeeegegeaaaaaaaa
    aaaahjhjhjhjhjhjhjhjhjhjhjhjhgggggggggegegegegegegegegegaaaaaaaa
    aaaaahjhjhjhjhjhjhjhjhjhjhjhjhjggggggggggegegegegegegejhaaaaeaaa
    aeaaaaaaththththththhjhjhjhjhjhgggggggggggggggggegeghjhaaaeeaaaa
    aaeeaaaaaaaaaahthththththhjhjhjhggggggggggggggghjhjhjtaaaeaaaaaa
    aaaaeeeeeaaaaaaaaaaaaaaaththtjhjhjhjhjhjhjhjhjhjhhthaaaeeaaaaaaa
    acaeecacaeeeeeeeecacacacacachthththththththththtacacacecacacacac
    cacaceeecacacacaceeeeacaeecacacacacacacacacacacacacacecaeecacaca
    acacacaceeeeeeeeecacacacaceeeeacacacacacacacaceeeeecaceeacacacac
    cacacacacacacacacacacacacacacaeeeeeeeeeeeeeeeecacacacecacacacaca
    acacacacacacacacacacacacacacacacacacacacacacacacacacacacacacacac
    ccccccccccccccccccccccccccccccccccceeeeeeeeecccccccccccccccccccc
    cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc
    cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc
    """

/// The picture with hard 16x16 squares per pixel, ready to be scaled down.
/// `margin` repeats the outermost pixels that many times on every side.
func pixelArtImage(margin: Int = 0) -> CGImage {
    let rows = pixelArt.split(separator: "\n")
    precondition(rows.count == 64 && rows.allSatisfy { $0.count == 64 }, "the picture must be 64x64")
    let side = 64 + 2 * margin
    let ctx = CGContext(
        data: nil, width: side * 16, height: side * 16, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let letters = rows.map(Array.init)
    for y in 0..<side {
        for x in 0..<side {
            let letter = letters[min(max(y - margin, 0), 63)][min(max(x - margin, 0), 63)]
            ctx.setFillColor(rgb(palette[letter]!))
            ctx.fill(CGRect(x: x * 16, y: (side - 1 - y) * 16, width: 16, height: 16))
        }
    }
    return ctx.makeImage()!
}

let picture = pixelArtImage()
let bleedMargin = 8
let bleedPicture = pixelArtImage(margin: bleedMargin)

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
    ctx.interpolationQuality = .high
    if fullBleed {
        ctx.draw(picture, in: plate)
        return
    }

    // Apple's template puts a soft drop shadow under the plate, and Tahoe's
    // legacy-icon check appears to expect it. The layer casts the shadow of
    // the clipped picture, so no backing color shows around the edge.
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x000000, 0.30))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(squirclePath(in: plate, cornerBox: 261))
    ctx.clip()
    // Fills the whole plate so the silhouette is exactly the squircle
    // (gaps would re-trigger the legacy treatment). The picture runs past the
    // clip, so only the clip softens the edge; its own border would add a
    // second, paler one at small sizes.
    let bleed = plate.width / 64 * CGFloat(bleedMargin)
    ctx.draw(bleedPicture, in: plate.insetBy(dx: -bleed, dy: -bleed))
    ctx.endTransparencyLayer()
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

// No 16 and 32 px pictures: at those sizes macOS 26 and 27 don't recognize the
// rounded shape and shrink them onto a gray plate. Without them macOS scales
// the 64 px picture down and shows it as it is.
for (points, scale) in [(32, 2), (128, 1), (128, 2),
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
