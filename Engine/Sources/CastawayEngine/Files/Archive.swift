import Foundation

/// The named entries inside the pair of game files.
struct Archive {
    private static let headerLength = 6
    private static let nameWidth = 13

    private(set) var names: [String] = []
    private var contents: [String: ArraySlice<UInt8>] = [:]

    init(index: [UInt8], volume: [UInt8]) throws {
        var reader = ByteReader(index)
        let count: Int
        do {
            _ = try reader.take(Self.headerLength)
            guard try reader.paddedText(width: Self.nameWidth).uppercased() == "RESOURCE.001" else {
                throw GameFileError.notAnIndex
            }
            count = Int(try reader.word())
        } catch is ByteReader.PastEnd {
            throw GameFileError.notAnIndex
        }
        guard reader.remaining >= count * 8 else { throw GameFileError.cutOff("RESOURCE.MAP") }

        for _ in 0..<count {
            _ = try reader.long()
            let offset = Int(try reader.long())
            guard offset < volume.count else { throw GameFileError.cutOff("RESOURCE.001") }
            var entry = ByteReader(volume[offset...])
            do {
                let name = try entry.paddedText(width: Self.nameWidth).uppercased()
                let size = Int(try entry.long())
                let body = try entry.take(size)
                if contents.updateValue(body, forKey: name) == nil { names.append(name) }
            } catch is ByteReader.PastEnd {
                throw GameFileError.cutOff("RESOURCE.001")
            }
        }
    }

    subscript(name: String) -> ArraySlice<UInt8>? { contents[name.uppercased()] }
}
