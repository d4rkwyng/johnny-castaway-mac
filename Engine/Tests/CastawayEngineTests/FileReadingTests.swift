import XCTest
@testable import CastawayEngine

final class FileReadingTests: XCTestCase {
    // MARK: Packing

    func testRunsRepeatAndCopy() throws {
        let packed: [UInt8] = [1, 6, 0, 0, 0, 0x84, 7, 2, 1, 2]
        XCTAssertEqual(try Unpacker.unpack(packed[...]), [7, 7, 7, 7, 1, 2])
    }

    func testRunsThatEndTooEarlyAreAnError() {
        let packed: [UInt8] = [1, 6, 0, 0, 0, 0x84, 7, 5, 1]
        XCTAssertThrowsError(try Unpacker.unpack(packed[...]))
    }

    /// Codes of nine bits, lowest bit first.
    private func packCodes(_ codes: [Int], size: UInt8) -> [UInt8] {
        var bits: [Bool] = []
        for code in codes { bits += (0..<9).map { code >> $0 & 1 == 1 } }
        while bits.count % 8 != 0 { bits.append(false) }
        let bytes = stride(from: 0, to: bits.count, by: 8).map { start in
            (0..<8).reduce(UInt8(0)) { $0 | (bits[start + $1] ? 1 << UInt8($1) : 0) }
        }
        return [2, size, 0, 0, 0] + bytes
    }

    func testCodesCanNameTheEntryBeingMade() throws {
        // "A", then the entry made of "A" and its own first letter, twice.
        XCTAssertEqual(try Unpacker.unpack(packCodes([65, 257, 258], size: 6)[...]), Array("AAAAAA".utf8))
    }

    func testAResetSkipsToTheNextGroupAndCarriesTheLastTextOver() throws {
        let codes: [Int] = [65, 66, 256] + [0, 0, 0, 0, 0] + [67, 68, 257]
        // After the reset "BC" is entry 256 and "CD" is entry 257.
        XCTAssertEqual(try Unpacker.unpack(packCodes(codes, size: 6)[...]), Array("ABCDCD".utf8))
    }

    func testImpossibleCodesAreAnError() {
        XCTAssertThrowsError(try Unpacker.unpack(packCodes([300], size: 4)[...]))
        XCTAssertThrowsError(try Unpacker.unpack(packCodes([65, 400], size: 4)[...]))
    }

    func testHugeSizesAreRefused() {
        let packed: [UInt8] = [1, 0xFF, 0xFF, 0xFF, 0xFF, 0x81, 0]
        XCTAssertThrowsError(try Unpacker.unpack(packed[...]))
    }

    // MARK: Damaged files

    func testEmptyFilesGiveAnError() {
        XCTAssertThrowsError(try GameFiles(index: Data(), volume: Data())) {
            XCTAssertEqual($0 as? GameFileError, .notAnIndex)
        }
    }

    func testAMissingFolderGivesAReadableError() {
        XCTAssertThrowsError(try GameFiles(folder: URL(fileURLWithPath: "/nowhere-at-all"))) {
            XCTAssertEqual($0.localizedDescription, "The game files are incomplete: RESOURCE.MAP is missing.")
        }
    }

    func testChunksInsideChunksHaveALimit() {
        var bytes: [UInt8] = []
        for _ in 0..<50 {
            var writer = ByteWriter()
            writer.text("ABC:", width: 4)
            writer.long(UInt32(bytes.count) | 0x8000_0000)
            bytes = writer.bytes + bytes
        }
        XCTAssertThrowsError(try Chunk.list(in: bytes[...], entry: "TEST"))
    }

    // MARK: The real files

    func testEveryEntryIsFoundAndReads() throws {
        let raw = try GameFixture.rawFiles()
        let archive = try Archive(index: [UInt8](raw.index), volume: [UInt8](raw.volume))
        XCTAssertEqual(archive.names.count, 180)
        let chunked = archive.names.filter { (try? Chunk.list(in: archive[$0]!, entry: $0)) != nil }
        XCTAssertEqual(chunked.count, 179)
        XCTAssertNotNil(archive["files.vin"])
    }

    func testScriptsHaveTheRightNumberOfFrames() throws {
        let files = try GameFixture.files()
        XCTAssertEqual(files.reels.count, 41)
        for reel in files.reels.values { XCTAssertEqual(reel.frames.count, reel.statedFrameCount, reel.name) }
        XCTAssertEqual(files.reels.values.reduce(0) { $0 + $1.frames.count }, 6631)
        XCTAssertEqual(files.reels.values.reduce(0) { $0 + $1.sections.count }, 611)
        XCTAssertEqual(files.screenplays.count, 10)
    }

    func testPaletteOrder() throws {
        let palette = try GameFixture.files().palette
        XCTAssertEqual(palette[5], PaletteColor(red: 0, green: 0, blue: 0))
        XCTAssertEqual(palette[15], PaletteColor(red: 255, green: 255, blue: 255))
    }

    func testShortenedFilesGiveAnError() throws {
        let raw = try GameFixture.rawFiles()
        for share in stride(from: 0.0, to: 1.0, by: 0.1) {
            let index = raw.index.prefix(Int(Double(raw.index.count) * share))
            XCTAssertThrowsError(try GameFiles(index: index, volume: raw.volume)) { XCTAssert($0 is GameFileError) }
            let volume = raw.volume.prefix(Int(Double(raw.volume.count) * share))
            XCTAssertThrowsError(try GameFiles(index: raw.index, volume: volume)) { XCTAssert($0 is GameFileError) }
        }
    }

    /// Scrambled files either give an error or still play. They never crash.
    func testScrambledFilesNeverCrash() throws {
        let raw = try GameFixture.rawFiles()
        var dice = Dice(seed: 99)
        for round in 0..<60 {
            var volume = raw.volume
            var index = raw.index
            for _ in 0..<(round % 6 + 1) {
                volume[dice.number(in: 0...volume.count - 1)] = UInt8(dice.number(in: 0...255))
            }
            if round % 10 == 9 { index[dice.number(in: 0...index.count - 1)] = UInt8(dice.number(in: 0...255)) }
            do {
                let files = try GameFiles(index: index, volume: volume)
                let show = Show(files: files, seed: UInt64(round), clock: TestClock().clock)
                for _ in 0..<400 { show.step() }
            } catch {
                XCTAssert(error is GameFileError, "\(error)")
            }
        }
    }
}
