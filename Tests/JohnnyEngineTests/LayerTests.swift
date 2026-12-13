//
//  Johnny Castaway for macOS — synthetic-fixture tests (CI-safe).
//  GPL-3.0-or-later; see LICENSE.
//

import Testing
@testable import JohnnyEngine

private let red = makePixel(r: 252, g: 0, b: 0)
private let green = makePixel(r: 0, g: 252, b: 0)
private let blue = makePixel(r: 0, g: 0, b: 255)

private func testPalette() -> Palette {
    var colors = [PalResource.Color](repeating: .init(r: 0, g: 0, b: 0), count: 256)
    colors[1] = .init(r: 63, g: 0, b: 0)
    colors[2] = .init(r: 0, g: 63, b: 0)
    return Palette(PalResource(name: "T.PAL", colors: colors))
}

@Suite struct LayerTests {

    @Test func fillRectRespectsClip() {
        let layer = Layer()
        layer.clip = ClipRect(x: 10, y: 10, width: 5, height: 5)
        layer.fillRect(x: 0, y: 0, width: 100, height: 100, pixel: red)
        #expect(layer.pixels[10 * Layer.width + 10] == red)
        #expect(layer.pixels[14 * Layer.width + 14] == red)
        #expect(layer.pixels[15 * Layer.width + 14] == colorKeyPixel)
        #expect(layer.pixels[9 * Layer.width + 10] == colorKeyPixel)
    }

    @Test func blitSkipsColorKeyAndFlips() {
        let sprite = Sprite(width: 2, height: 1, pixels: [red, green])
        let layer = Layer()
        layer.blit(sprite, x: 0, y: 0)
        #expect(layer.pixels[0] == red && layer.pixels[1] == green)

        let flipped = Layer()
        flipped.blit(sprite, x: 0, y: 0, flipped: true)
        #expect(flipped.pixels[0] == green && flipped.pixels[1] == red)

        let keyed = Sprite(width: 2, height: 1, pixels: [colorKeyPixel, blue])
        let dest = Layer(filledWith: red)
        dest.blit(keyed, x: 0, y: 0)
        #expect(dest.pixels[0] == red && dest.pixels[1] == blue)
    }

    @Test func blitOffscreenIsClippedNotCrashing() {
        let sprite = Sprite(width: 4, height: 4, pixels: [Pixel](repeating: red, count: 16))
        let layer = Layer()
        layer.blit(sprite, x: -2, y: -2)
        layer.blit(sprite, x: Layer.width - 2, y: Layer.height - 2)
        layer.blit(sprite, x: 5000, y: 5000)
        #expect(layer.pixels[0] == red)
        #expect(layer.pixels[Layer.width * Layer.height - 1] == red)
    }

    @Test func lineDoesNotDrawEndpoint() {
        let layer = Layer()
        layer.drawLine(x1: 0, y1: 0, x2: 3, y2: 0, pixel: red)
        #expect(layer.pixels[0] == red && layer.pixels[2] == red)
        #expect(layer.pixels[3] == colorKeyPixel)
    }

    @Test func compositeSkipsColorKey() {
        let base = Layer(filledWith: blue)
        let top = Layer()
        top.putPixel(5, 5, red)
        base.composite(top)
        #expect(base.pixels[5 * Layer.width + 5] == red)
        #expect(base.pixels[0] == blue)
    }
}

@Suite struct PixelDecoderTests {

    @Test func decodesHighNibbleFirst() {
        let px = PixelDecoder.decode4bpp([0x12], width: 2, height: 1, palette: testPalette())
        #expect(px == [red, green])
    }

    /// Truncated or odd-sized payloads must yield exactly width*height
    /// pixels instead of trapping (a corrupt-but-parseable import).
    @Test func truncatedAndOddDataIsPadded() {
        let pal = testPalette()
        let short = PixelDecoder.decode4bpp([0x12], width: 4, height: 2, palette: pal)
        #expect(short.count == 8)
        #expect(short[0] == red && short[1] == green)
        #expect(short[2] == pal[0])

        let odd = PixelDecoder.decode4bpp([0x12, 0x10], width: 3, height: 1, palette: pal)
        #expect(odd.count == 3)
    }

    @Test func spriteSheetWithShortDataDoesNotTrap() {
        let bmp = BmpResource(
            name: "T.BMP", width: 4, height: 2, numImages: 2,
            widths: [2, 2], heights: [2, 2], data: [0x12, 0x21, 0x12])
        let sprites = PixelDecoder.decodeSprites(bmp, palette: testPalette())
        #expect(sprites.count == 2)
        #expect(sprites.allSatisfy { $0.pixels.count == $0.width * $0.height })
    }
}
