import CoreGraphics
import XCTest
@testable import CastawayEngine

final class DrawingTests: XCTestCase {
    private let blank = Canvas(filledWith: 0)

    private func pixels(_ canvas: Canvas, _ color: UInt8) -> Set<Point> {
        var found: Set<Point> = []
        for y in 0..<Canvas.height {
            for x in 0..<Canvas.width where canvas[x, y] == color { found.insert(Point(x: x, y: y)) }
        }
        return found
    }

    func testALineLeavesOutItsEnd() {
        var canvas = blank
        canvas.line(from: Point(x: 2, y: 3), to: Point(x: 5, y: 3), color: 1)
        XCTAssertEqual(pixels(canvas, 1), [Point(x: 2, y: 3), Point(x: 3, y: 3), Point(x: 4, y: 3)])
    }

    func testABoxHasAnOutlineAndAFill() {
        var canvas = blank
        canvas.box(Area(x: 10, y: 10, width: 4, height: 3), outline: 1, fill: 2)
        XCTAssertEqual(pixels(canvas, 1).count, 10)
        XCTAssertEqual(pixels(canvas, 2), [Point(x: 11, y: 11), Point(x: 12, y: 11)])
    }

    func testAnOvalTouchesAllSidesAndIsEven() {
        for (width, height) in [(1, 1), (2, 2), (9, 9), (20, 11), (7, 30)] {
            var canvas = blank
            canvas.oval(Area(x: 50, y: 60, width: width, height: height), outline: 1, fill: 2)
            let all = pixels(canvas, 1).union(pixels(canvas, 2))
            XCTAssertEqual(all.map(\.x).min(), 50)
            XCTAssertEqual(all.map(\.x).max(), 49 + width)
            XCTAssertEqual(all.map(\.y).min(), 60)
            XCTAssertEqual(all.map(\.y).max(), 59 + height)
            XCTAssertEqual(all, Set(all.map { Point(x: 99 + width - $0.x, y: $0.y) }))
            XCTAssertEqual(all, Set(all.map { Point(x: $0.x, y: 119 + height - $0.y) }))
            for inside in pixels(canvas, 2) {
                for step in [Point(x: 1, y: 0), Point(x: -1, y: 0), Point(x: 0, y: 1), Point(x: 0, y: -1)] {
                    XCTAssert(all.contains(inside + step))
                }
            }
        }
    }

    func testDrawingOutsideThePictureIsHarmless() {
        var canvas = blank
        let far = 40_000
        canvas.box(Area(x: -far, y: -far, width: 2 * far, height: 2 * far), outline: 1, fill: 2)
        canvas.oval(Area(x: -far, y: 100, width: 2 * far, height: 50), outline: 1, fill: 3)
        canvas.oval(Area(x: 5, y: 5, width: -3, height: 0), outline: 1, fill: 3)
        canvas.line(from: Point(x: -far, y: -far), to: Point(x: far, y: far), color: 4)
        canvas.dot(-1, 480, color: 4)
        XCTAssertEqual(canvas[0, 0], 4)
    }

    func testSpritesAreClippedMirroredAndSeeThrough() {
        let sheet = SpriteSheet(sprites: [.init(width: 3, height: 2, offset: 0)], pixels: [1, 0, 2, 3, 4, 5])
        var canvas = Canvas(filledWith: 9)
        canvas.draw(sheet, 0, at: Point(x: -1, y: 0))
        XCTAssertEqual([canvas[0, 0], canvas[1, 0], canvas[0, 1], canvas[1, 1]], [9, 2, 4, 5])
        canvas.draw(sheet, 0, at: Point(x: 10, y: 10), mirrored: true)
        XCTAssertEqual([canvas[10, 10], canvas[11, 10], canvas[12, 10]], [2, 9, 1])
        canvas.draw(sheet, 7, at: .zero)
        canvas.draw(sheet, 0, at: Point(x: 20, y: 20), clip: Area(left: 21, top: 21, right: 22, bottom: 40))
        XCTAssertEqual([canvas[20, 21], canvas[21, 21], canvas[22, 21], canvas[21, 20]], [9, 4, 9, 9])
    }

    /// Whitecaps stay off what was added, and come back when it's gone.
    func testPuttingBackAlsoUncoversTheSea() throws {
        var stage = Stage(), dice = Dice(seed: 1)
        stage.set(Scenery(files: try GameFixture.files(), setting: Setting(), dice: &dice))
        let everything = Area(x: 0, y: 0, width: 640, height: 480), spot = Area(x: 5, y: 5, width: 2, height: 2)
        XCTAssertEqual(stage.cover[5, 5], 0)
        stage.remember(everything)
        stage.keep([.box(spot, outline: 3, fill: 3, clip: Canvas.area)], in: everything)
        XCTAssertEqual(stage.cover[5, 5], 1)
        stage.putBack(everything)
        XCTAssertEqual(stage.cover[5, 5], 0)
    }

    /// The picture for the screen has the same colors as the plain bytes.
    func testTheScreenPictureHasTheRightColors() throws {
        var palette: [PaletteColor] = []
        for shade: UInt8 in 0..<16 {
            palette.append(PaletteColor(red: shade * 16, green: 255 - shade, blue: shade * 3))
        }
        var pixels: [UInt8] = []
        for y in 0..<480 {
            for x in 0..<640 { pixels.append(UInt8((x + y) % 16)) }
        }
        let picture = ShowPicture(pixels: pixels, palette: palette)
        let image = try XCTUnwrap(picture.cgImage())
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 640 * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 640, height: 480))
        let drawn = UnsafeRawBufferPointer(start: try XCTUnwrap(context.data), count: 640 * 480 * 4)
        let plain = picture.rgba()
        XCTAssertEqual(plain.count, drawn.count)
        let wrong = plain.indices.filter { (index: Int) -> Bool in index % 4 != 3 && drawn[index] != plain[index] }
        XCTAssertEqual(wrong.count, 0)

        XCTAssertEqual(picture, ShowPicture(pixels: pixels, palette: palette))
        XCTAssertNotEqual(picture, ShowPicture(pixels: pixels, palette: palette.reversed()))
        XCTAssertNotEqual(picture, ShowPicture(pixels: Array(pixels.dropLast()) + [0], palette: palette))
    }

    /// Colors made for a display with another color space look the same.
    func testColorsForADisplayLookTheSame() throws {
        let palette: [PaletteColor] = [
            PaletteColor(red: 255, green: 255, blue: 255), PaletteColor(red: 200, green: 40, blue: 40),
            PaletteColor(red: 20, green: 160, blue: 90), PaletteColor(red: 0, green: 0, blue: 0),
        ]
        var pixels: [UInt8] = []
        for index in 0..<(640 * 480) { pixels.append(UInt8(index % 4)) }
        let picture = ShowPicture(pixels: pixels, palette: palette)
        let wide = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let colors = ScreenColors(palette: palette, space: wide)
        XCTAssertEqual(colors.space, wide)
        let image = try XCTUnwrap(picture.cgImage(colors: colors))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 640 * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 640, height: 480))
        let drawn = UnsafeRawBufferPointer(start: try XCTUnwrap(context.data), count: 16)
        let plain = picture.rgba()
        for index in 0..<16 where index % 4 != 3 {
            XCTAssertEqual(Int(drawn[index]), Int(plain[index]), accuracy: 2)
        }
        // The plain red isn't the same number in the wider space.
        let raw = try XCTUnwrap(image.dataProvider?.data as Data?)
        XCTAssertNotEqual(raw[6], 200)

        let gray = ScreenColors(palette: palette, space: CGColorSpaceCreateDeviceGray())
        XCTAssertEqual(gray.space.model, .rgb)
    }

    func testDiceAreRepeatableAndFair() {
        var one = Dice(seed: 5), two = Dice(seed: 5)
        XCTAssertEqual((0..<50).map { _ in one.next() }, (0..<50).map { _ in two.next() })
        var counts = [Int](repeating: 0, count: 3)
        for _ in 0..<9000 { counts[one.pick([0, 1, 2], weight: { $0 })!] += 1 }
        XCTAssertEqual(counts[0], 0)
        XCTAssertEqual(Double(counts[2]) / Double(counts[1]), 2, accuracy: 0.2)
    }
}
