import Foundation

/// Expands the two kinds of packed data in the game files.
enum Unpacker {
    enum Problem: String, Error {
        case unknownMethod = "unknown packing method"
        case tooLarge = "stated size is too large"
        case tooShort = "the data ends too early"
        case impossibleCode = "impossible code"
    }

    /// The largest real chunk is about 150 KB.
    static let largestSize = 4 << 20

    static func unpack(_ packed: ArraySlice<UInt8>) throws -> [UInt8] {
        var reader = ByteReader(packed)
        guard let method = try? reader.byte(), let stated = try? reader.long() else { throw Problem.tooShort }
        guard stated <= largestSize else { throw Problem.tooLarge }
        let body = packed[reader.position...]
        switch method {
        case 1: return try expandRuns(body, size: Int(stated))
        case 2: return try expandCodes(body, size: Int(stated))
        default: throw Problem.unknownMethod
        }
    }

    private static func expandRuns(_ packed: ArraySlice<UInt8>, size: Int) throws -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(size)
        var reader = ByteReader(packed)
        do {
            while output.count < size {
                let control = try reader.byte()
                let length = min(Int(control & 0x7F), size - output.count)
                if control & 0x80 != 0 {
                    output.append(contentsOf: repeatElement(try reader.byte(), count: length))
                } else {
                    output.append(contentsOf: try reader.take(length))
                }
            }
        } catch is ByteReader.PastEnd {
            throw Problem.tooShort
        }
        return output
    }

    // MARK: Dictionary codes

    /// Reads codes of a varying width, lowest bit first, in groups of eight.
    private struct CodeReader {
        let bytes: ArraySlice<UInt8>
        var width = 9 {
            didSet { if width != oldValue { codesInRun = 0 } }
        }
        private var bitPosition = 0
        private var codesInRun = 0

        init(_ bytes: ArraySlice<UInt8>) { self.bytes = bytes }

        mutating func next() -> Int? {
            guard bitPosition + width <= bytes.count * 8 else { return nil }
            var value = 0
            for offset in 0..<3 {
                let index = bytes.startIndex + bitPosition / 8 + offset
                if index < bytes.endIndex { value |= Int(bytes[index]) << (8 * offset) }
            }
            value = (value >> (bitPosition % 8)) & ((1 << width) - 1)
            bitPosition += width
            codesInRun += 1
            return value
        }

        /// Codes are written in eights, so an unfinished group has filler after it.
        mutating func finishGroup() {
            let used = codesInRun % 8
            if used != 0 { bitPosition += (8 - used) * width }
            codesInRun = 0
        }
    }

    private static func expandCodes(_ packed: ArraySlice<UInt8>, size: Int) throws -> [UInt8] {
        let resetCode = 256, narrowest = 9, widest = 12, slotLimit = 4096

        // Every string in the dictionary is a stretch of the output: the text
        // of the code before it plus one byte. So remembering where it starts
        // and how long it is takes the place of a table of strings.
        var starts = [Int](repeating: 0, count: slotLimit)
        var lengths = [Int](repeating: 0, count: slotLimit)
        var slotsInUse = resetCode + 1
        var previous: (start: Int, length: Int)?

        var output: [UInt8] = []
        output.reserveCapacity(size)
        var codes = CodeReader(packed)

        while output.count < size {
            guard let code = codes.next() else { throw Problem.tooShort }
            if code == resetCode {
                codes.finishGroup()
                codes.width = narrowest
                slotsInUse = resetCode
                continue
            }

            let start = output.count
            if let previous, slotsInUse < slotLimit {
                // The new string's last byte is the first one written next.
                starts[slotsInUse] = previous.start
                lengths[slotsInUse] = previous.length + 1
                slotsInUse += 1
            }
            if code < resetCode {
                output.append(UInt8(code))
            } else {
                guard code < slotsInUse else { throw Problem.impossibleCode }
                // One byte at a time, because the newest string can overlap
                // the place it's being written to.
                let from = starts[code]
                for offset in 0..<min(lengths[code], size - start) {
                    output.append(output[from + offset])
                }
            }
            previous = (start, output.count - start)
            if slotsInUse >= 1 << codes.width, codes.width < widest { codes.width += 1 }
        }
        return output
    }
}
