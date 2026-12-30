//
//  Johnny Castaway — the looks of the picture: the saved choice, and that
//  each draws what it should.
//

@testable import CastawayEngine
import Foundation
import Metal
import QuartzCore
import Testing
@testable import JohnnyKit

@Suite struct LookChoiceTests {
    private func withDefaults(_ test: (UserDefaults) -> Void) {
        let name = "jc-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        test(defaults)
        defaults.removePersistentDomain(forName: name)
    }

    @Test func choiceIsKept() {
        withDefaults { defaults in
            #expect(PictureLook.saved(in: defaults) == .original)
            for look in PictureLook.available {
                look.save(in: defaults)
                #expect(PictureLook.saved(in: defaults) == look)
            }
        }
    }

    /// Version 0.4.1 had only a switch for smooth colors.
    @Test func smoothColorsAreTakenOver() {
        withDefaults { defaults in
            defaults.set(true, forKey: "smoothColors")
            #expect(PictureLook.saved(in: defaults) == .smoothColors)
            PictureLook.original.save(in: defaults)
            #expect(PictureLook.saved(in: defaults) == .original)
            defaults.set("from the future", forKey: "look")
            #expect(PictureLook.saved(in: defaults) == .smoothColors)
        }
    }

    @Test func nextGoesAround() {
        var look = PictureLook.original, seen: [PictureLook] = []
        for _ in PictureLook.available {
            seen.append(look)
            look = look.next
        }
        #expect(seen == PictureLook.available && look == .original)
    }
}

@Suite struct LookPlaceTests {
    @Test func barsOnTheSides() {
        let (frame, area) = LookPainter.place(inWidth: 2000, height: 960, fills: false)
        #expect(frame == SIMD4(360, 0, 1280, 960))
        #expect(area.x == 360 && area.y == 0 && area.width == 1280 && area.height == 960)
    }

    @Test func fillingCutsTopAndBottom() {
        let (frame, area) = LookPainter.place(inWidth: 1280, height: 900, fills: true)
        #expect(frame == SIMD4(0, -30, 1280, 960))
        #expect(area.x == 0 && area.y == 0 && area.width == 1280 && area.height == 900)
    }

    @Test func areaStaysInsideAtAnySize() {
        for width in stride(from: 1, to: 3000, by: 97) {
            for height in stride(from: 1, to: 2000, by: 83) {
                for fills in [false, true] {
                    let area = LookPainter.place(inWidth: width, height: height, fills: fills).area
                    #expect(area.width >= 1 && area.height >= 1)
                    #expect(area.x + area.width <= width && area.y + area.height <= height)
                }
            }
        }
    }
}

/// On a machine without Metal there's nothing to draw with.
@MainActor @Suite(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) struct LookDrawingTests {
    /// Green with a white triangle, whose long side is a staircase.
    private static func stairs() -> ShowPicture {
        var pixels = [UInt8](repeating: 1, count: 640 * 480)
        for y in 100..<300 {
            for x in 100..<(100 + y - 99) { pixels[y * 640 + x] = 2 }
        }
        var palette = [PaletteColor](repeating: PaletteColor(red: 0, green: 0, blue: 0), count: 16)
        palette[1] = PaletteColor(red: 0, green: 128, blue: 0)
        palette[2] = PaletteColor(red: 255, green: 255, blue: 255)
        return ShowPicture(pixels: pixels, palette: palette)
    }

    /// Blue, green, red, alpha per pixel.
    private func draw(_ picture: ShowPicture, _ look: PictureLook, width: Int, height: Int) throws -> [UInt8] {
        let painter = try #require(LookPainter())
        let plan = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        plan.usage = .renderTarget
        plan.storageMode = .private
        let device = try #require(LookShop.shared?.device)
        let target = try #require(device.makeTexture(descriptor: plan))
        let bytes = try #require(device.makeBuffer(length: width * height * 4, options: .storageModeShared))
        // More often than there are inputs, so that a missing signal would hang.
        for _ in 0..<5 {
            let buffer = try #require(painter.draw(picture, look: look, fills: false, to: target))
            let copy = try #require(buffer.makeBlitCommandEncoder())
            copy.copy(
                from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                sourceSize: MTLSize(width: width, height: height, depth: 1), to: bytes, destinationOffset: 0,
                destinationBytesPerRow: width * 4, destinationBytesPerImage: width * height * 4)
            copy.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
            #expect(buffer.error == nil)
        }
        return [UInt8](UnsafeRawBufferPointer(start: bytes.contents(), count: width * height * 4))
    }

    @Test func shadersCompile() {
        #expect(LookShop.shared != nil)
    }

    @Test(arguments: [PictureLook.crispEdges, .roundEdges]) func plainAreasKeepTheirColor(look: PictureLook) throws {
        let drawn = try draw(Self.stairs(), look, width: 1500, height: 960)
        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(drawn[(y * 1500 + x) * 4..<(y * 1500 + x) * 4 + 3]) }
        #expect(pixel(10, 480) == [0, 0, 0]) // the bar on the left
        #expect(pixel(110 + 1000, 100) == [0, 128, 0])
        #expect(pixel(110 + 220, 580) == [255, 255, 255])
    }

    /// Along the slanted side the drawing is no longer a staircase, but there's
    /// as much white as before.
    @Test(arguments: [PictureLook.crispEdges, .roundEdges]) func stairsBecomeSlanted(look: PictureLook) throws {
        let drawn = try draw(Self.stairs(), look, width: 2560, height: 1920)
        func end(_ y: Int) -> Int {
            var x = 400
            while drawn[(y * 2560 + x) * 4] > 187 { x += 1 }
            return x
        }
        let ends = (800..<1000).map(end)
        let steps = zip(ends, ends.dropFirst()).map { $1 - $0 }
        #expect(steps.allSatisfy { (0...3).contains($0) }, "a stair of the original would be 4")
        #expect(abs((ends.last! - ends.first!) - 199) <= 4)
    }

    /// The glow, the lines and the stripes only move light around.
    @Test func monitorIsAsBright() throws {
        var palette = [PaletteColor](repeating: PaletteColor(red: 0, green: 0, blue: 0), count: 16)
        palette[1] = PaletteColor(red: 100, green: 100, blue: 100)
        let gray = ShowPicture(pixels: [UInt8](repeating: 1, count: 640 * 480), palette: palette)
        for (width, height) in [(900, 675), (1920, 1440)] {
            let drawn = try draw(gray, .oldMonitor, width: width, height: height)
            var light = 0.0, count = 0
            for y in (height / 3)..<(height * 2 / 3) {
                for x in (width / 3)..<(width / 3 + 300) {
                    for part in 0..<3 {
                        light += pow((Double(drawn[(y * width + x) * 4 + part]) / 255 + 0.055) / 1.055, 2.4)
                        count += 1
                    }
                }
            }
            let expected = pow((100.0 / 255 + 0.055) / 1.055, 2.4)
            #expect(abs(light / Double(count) / expected - 1) < 0.12)
        }
    }
}

@MainActor @Suite struct PictureScreenTests {
    private let picture = ShowPicture(
        pixels: (0..<(640 * 480)).map { UInt8($0 % 16) },
        palette: (0..<16).map { PaletteColor(red: UInt8($0) * 17, green: 0, blue: 0) })

    @Test func lookChangesThePictureAtOnce() throws {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 320, height: 240)
        let screen = PictureScreen(host: host)
        screen.look = .smoothColors
        #expect(host.contents == nil)
        screen.show(picture)
        let first = try #require(host.contents as AnyObject?)
        screen.look = .smoothColors
        #expect(host.contents as AnyObject? === first)
        screen.look = .original
        #expect(host.contents != nil && host.contents as AnyObject? !== first)
        screen.clear()
        #expect(host.contents == nil && host.sublayers == nil)
    }

    /// The plain picture stays until the shaders are compiled.
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func metalLookTakesOver() async throws {
        let host = CALayer()
        host.bounds = CGRect(x: 0, y: 0, width: 320, height: 240)
        let screen = PictureScreen(host: host)
        screen.look = .crispEdges
        screen.show(picture)
        #expect(host.contents != nil || host.sublayers?.count == 1)
        for _ in 0..<600 where host.sublayers == nil { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(host.sublayers?.count == 1 && host.contents == nil)
        screen.look = .original
        #expect(host.sublayers?.isEmpty != false && host.contents != nil)
    }

    /// Before the view has a size, there's still something to see.
    @Test func noSizeYet() {
        let host = CALayer()
        let screen = PictureScreen(host: host)
        screen.look = .roundEdges
        screen.show(picture)
        #expect(host.contents != nil)
    }
}
