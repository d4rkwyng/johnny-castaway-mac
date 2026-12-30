import Foundation

/// Reads little-endian values from a stretch of bytes and never past its end.
struct ByteReader {
    struct PastEnd: Error {}

    let bytes: ArraySlice<UInt8>
    private(set) var position: Int

    init(_ bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        position = bytes.startIndex
    }

    init(_ bytes: [UInt8]) { self.init(bytes[...]) }

    var remaining: Int { bytes.endIndex - position }
    var isAtEnd: Bool { remaining == 0 }

    mutating func byte() throws -> UInt8 {
        guard remaining >= 1 else { throw PastEnd() }
        defer { position += 1 }
        return bytes[position]
    }

    mutating func word() throws -> UInt16 {
        guard remaining >= 2 else { throw PastEnd() }
        defer { position += 2 }
        return UInt16(bytes[position]) | UInt16(bytes[position + 1]) << 8
    }

    mutating func signedWord() throws -> Int { Int(Int16(bitPattern: try word())) }

    mutating func long() throws -> UInt32 {
        let low = try word()
        return UInt32(low) | UInt32(try word()) << 16
    }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count >= 0, count <= remaining else { throw PastEnd() }
        defer { position += count }
        return bytes[position..<(position + count)]
    }

    /// Text up to the next zero byte. The zero is consumed.
    mutating func zeroTerminatedText() throws -> String {
        guard let end = bytes[position...].firstIndex(of: 0) else { throw PastEnd() }
        defer { position = end + 1 }
        return Self.text(bytes[position..<end])
    }

    /// Text in a field of fixed width, filled up with zeros.
    mutating func paddedText(width: Int) throws -> String {
        Self.text(try take(width).prefix { $0 != 0 })
    }

    private static func text(_ raw: ArraySlice<UInt8>) -> String {
        String(String.UnicodeScalarView(raw.map { UnicodeScalar($0) }))
    }
}
