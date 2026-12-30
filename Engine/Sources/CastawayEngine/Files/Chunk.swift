import Foundation

/// A tagged piece of an entry. A piece holds either bytes or further pieces.
struct Chunk {
    enum Content {
        case bytes(ArraySlice<UInt8>)
        case chunks([Chunk])
    }

    let tag: String
    let content: Content

    private static let deepest = 4

    static func list(in bytes: ArraySlice<UInt8>, entry: String, depth: Int = 0) throws -> [Chunk] {
        guard depth < deepest else {
            throw GameFileError.damaged(entry: entry, reason: "is nested too deeply")
        }
        var reader = ByteReader(bytes)
        var found: [Chunk] = []
        do {
            while !reader.isAtEnd {
                let tag = try reader.take(4)
                guard tag.last == UInt8(ascii: ":"), tag.allSatisfy({ (0x20..<0x7F).contains($0) }) else {
                    throw GameFileError.damaged(entry: entry, reason: "has an unreadable section heading")
                }
                let size = try reader.long()
                let body = try reader.take(Int(size & 0x7FFF_FFFF))
                let isContainer = size & 0x8000_0000 != 0
                found.append(Chunk(
                    tag: String(decoding: tag.dropLast(), as: UTF8.self),
                    content: isContainer
                        ? .chunks(try list(in: body, entry: entry, depth: depth + 1))
                        : .bytes(body)))
            }
        } catch is ByteReader.PastEnd {
            throw GameFileError.damaged(entry: entry, reason: "ends too early")
        }
        return found
    }
}

/// An entry's chunks, with lookups that give a readable error.
struct ChunkedEntry {
    let name: String
    let chunks: [Chunk]

    init(name: String, chunks: [Chunk]) {
        self.name = name
        self.chunks = chunks
    }

    init(name: String, archive: Archive) throws {
        guard let bytes = archive[name] else { throw GameFileError.missing(name) }
        self.init(name: name, chunks: try Chunk.list(in: bytes, entry: name))
    }

    func damaged(_ reason: String) -> GameFileError { .damaged(entry: name, reason: reason) }

    func bytes(_ tag: String) throws -> ArraySlice<UInt8> {
        for chunk in chunks where chunk.tag == tag {
            if case .bytes(let bytes) = chunk.content { return bytes }
        }
        throw damaged("has no \(tag) section")
    }

    func container(_ tag: String) throws -> ChunkedEntry {
        for chunk in chunks where chunk.tag == tag {
            if case .chunks(let inner) = chunk.content { return ChunkedEntry(name: name, chunks: inner) }
        }
        throw damaged("has no \(tag) group")
    }

    func unpacked(_ tag: String) throws -> [UInt8] {
        do {
            return try Unpacker.unpack(try bytes(tag))
        } catch let problem as Unpacker.Problem {
            throw damaged("could not be unpacked (\(tag), \(problem.rawValue))")
        }
    }

    /// A numbered list of texts, as used for section names and file names.
    func numberedTexts(_ tag: String) throws -> [(number: Int, text: String)] {
        var reader = ByteReader(try bytes(tag))
        do {
            let count = Int(try reader.word())
            return try (0..<count).map { _ in
                (Int(try reader.word()), try reader.zeroTerminatedText())
            }
        } catch is ByteReader.PastEnd {
            throw damaged("has a list that ends too early")
        }
    }
}
