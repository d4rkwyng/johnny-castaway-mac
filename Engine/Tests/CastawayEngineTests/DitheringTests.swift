import XCTest
@testable import CastawayEngine

final class DitheringTests: XCTestCase {
    /// One letter per pixel: a hexadecimal color number.
    private func picture(_ rows: String...) -> (pixels: [UInt8], width: Int, height: Int) {
        (rows.joined().map { UInt8(String($0), radix: 16)! }, rows[0].count, rows.count)
    }

    /// Where two colors were found, "x"; elsewhere ".".
    private func found(_ rows: String...) -> [String] {
        let pixels = rows.joined().map { UInt8(String($0), radix: 16)! }
        let pairs = Dithering.pairs(in: pixels, width: rows[0].count, height: rows.count)
        XCTAssertEqual(pairs.map { $0 & 0xF }, pixels)
        let marks = pairs.map { $0 >> 4 == $0 & 0xF ? "." : "x" }
        return stride(from: 0, to: marks.count, by: rows[0].count).map {
            marks[$0..<($0 + rows[0].count)].joined()
        }
    }

    func testCheckerboardIsFoundUpToItsEdge() {
        XCTAssertEqual(
            found("1111111", "1121211", "1212121", "1121211", "1111111"),
            [".......", ".xxxxx.", ".xxxxx.", ".xxxxx.", "......."])
        XCTAssertEqual(found("121", "212", "121"), ["xxx", "xxx", "xxx"])
    }

    func testBothColorsOfAPairAreKnown() {
        let (pixels, width, height) = picture("3a3", "a3a", "3a3")
        let pairs = Dithering.pairs(in: pixels, width: width, height: height)
        XCTAssertEqual(pairs, [0xA3, 0x3A, 0xA3, 0x3A, 0xA3, 0x3A, 0xA3, 0x3A, 0xA3])
    }

    func testLinesStripesAndDotsStay() {
        for rows in [
            ["21111", "12111", "11211", "11121", "11112"], // a diagonal
            ["12121", "12121", "12121", "12121", "12121"], // stripes
            ["11111", "12111", "11111", "11121", "11111"], // stars
            ["22222", "21112", "21112", "21112", "22222"], // a frame
        ] {
            let result = found(rows[0], rows[1], rows[2], rows[3], rows[4])
            XCTAssertEqual(result, Array(repeating: ".....", count: 5), rows.joined(separator: "/"))
        }
    }

    func testARowOfDotsCounts() {
        XCTAssertEqual(
            found("111111111", "112121211", "111111111", "113131311", "111111111", "121212121", "111111111"),
            [".........", ".........", ".........", ".........", ".........", ".xxxxxxx.", "........."])
    }

    func testAColumnOfDotsCounts() {
        XCTAssertEqual(
            found("1112", "1111", "1112", "1111", "1112", "1111", "1112", "1111"),
            ["...x", "...x", "...x", "...x", "...x", "...x", "...x", "...."])
    }

    func testPicturesTooSmallForAPattern() {
        XCTAssertEqual(found("12", "21"), ["..", ".."])
        XCTAssertEqual(Dithering.pairs(in: [], width: 0, height: 0), [])
    }

    func testBlendIsTheAverageLight() {
        let black = PaletteColor(red: 0, green: 0, blue: 0), white = PaletteColor(red: 255, green: 255, blue: 255)
        // Half the light of white is 188, not 128.
        XCTAssertEqual(black.blended(with: white), PaletteColor(red: 188, green: 188, blue: 188))
        XCTAssertEqual(white.blended(with: black), black.blended(with: white))
        XCTAssertEqual(white.blended(with: white), white)
    }

    /// A full picture with color 0 on every other pixel.
    private func pattern(_ color: (Int) -> UInt8) -> [UInt8] {
        var pixels: [UInt8] = []
        for y in 0..<480 {
            for x in 0..<640 { pixels.append((x + y) % 2 == 0 ? 0 : color(x)) }
        }
        return pixels
    }

    func testOnlyBlendsWhenAsked() {
        let palette = (0..<16).map { PaletteColor(red: UInt8($0) * 17, green: 0, blue: 0) }
        let pixels = pattern { _ in 15 }
        let picture = ShowPicture(pixels: pixels, palette: palette)
        XCTAssertEqual(picture.rgba().prefix(8), [0, 0, 0, 255, 255, 0, 0, 255])
        XCTAssertEqual(picture.rgba(blendsDithering: true).prefix(8), [188, 0, 0, 255, 188, 0, 0, 255])
    }

    #if canImport(CoreGraphics)
    func testScreenPictureMatchesTheBytes() throws {
        var palette: [PaletteColor] = []
        for shade: UInt8 in 0..<16 { palette.append(PaletteColor(red: shade * 17, green: 255 - shade * 9, blue: 40)) }
        let pixels = pattern { x in UInt8(x / 40) }
        let picture = ShowPicture(pixels: pixels, palette: palette)
        let image = try XCTUnwrap(picture.cgImage(colors: ScreenColors(palette: palette, blendsDithering: true)))
        let raw = [UInt8](try XCTUnwrap(image.dataProvider?.data as Data?))
        let plain = picture.rgba(blendsDithering: true)
        XCTAssertNotEqual(plain, picture.rgba())
        // Blue comes first in the picture for the screen.
        var wrong = 0
        for index in stride(from: 0, to: plain.count, by: 4) {
            let shown: [UInt8] = [raw[index + 2], raw[index + 1], raw[index]]
            if shown != Array(plain[index..<(index + 3)]) { wrong += 1 }
        }
        XCTAssertEqual(wrong, 0)
    }
    #endif

    /// The sea, the sand and the palm are full of checkerboards.
    func testOriginalArtworkGetsMoreColors() throws {
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.fades = false
        let show = Show(files: try GameFixture.files(), seed: 1, settings: settings)
        show.step()
        func colors(_ bytes: [UInt8]) -> Int {
            Set(stride(from: 0, to: bytes.count, by: 4).map { Array(bytes[$0..<($0 + 3)]) }).count
        }
        XCTAssertLessThanOrEqual(colors(show.picture.rgba()), 16)
        XCTAssertGreaterThan(colors(show.picture.rgba(blendsDithering: true)), 30)
    }
}
