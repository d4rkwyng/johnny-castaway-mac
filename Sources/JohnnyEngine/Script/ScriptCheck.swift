//
//  Johnny Castaway — checks scripts before they are played.
//
//  The interpreters are faithful ports that trust their bytecode, so a
//  damaged file could read past the end and crash the app on every launch.
//  Both checks walk a script exactly as the interpreter's loader does.
//  GPL-3.0-or-later; see LICENSE.
//

enum ScriptCheck {

    private static func word(_ data: [UInt8], _ offset: Int) -> Int {
        Int(data[offset]) | Int(data[offset + 1]) << 8
    }

    /// Every instruction is complete and every sprite slot exists.
    static func isPlayableTtm(_ data: [UInt8]) -> Bool {
        guard !data.isEmpty, data.count % 2 == 0 else { return false }
        var offset = 0
        while offset < data.count {
            let opcode = word(data, offset)
            offset += 2
            if opcode & 0x0F == 0x0F {
                guard let end = data[offset...].firstIndex(of: 0) else { return false }
                offset = end + 1 + (end + 1 - offset) % 2
            } else {
                let args = offset
                offset += (opcode & 0x0F) * 2
                guard offset <= data.count else { return false }
                if opcode == 0x1051, word(data, args) >= maxBmpSlots { return false }
            }
        }
        return offset == data.count
    }

    /// Every instruction is complete and every script slot exists.
    static func isPlayableAds(_ data: [UInt8]) -> Bool {
        guard !data.isEmpty, data.count % 2 == 0 else { return false }
        var offset = 0
        while offset < data.count {
            let opcode = word(data, offset)
            offset += 2
            let args = offset
            offset += 2 * (argumentCounts[opcode] ?? 0)
            guard offset <= data.count else { return false }
            if opcode == 0x2005, word(data, args) >= maxTtmSlots { return false }
            if opcode == 0x1520, word(data, args + 2) >= maxTtmSlots { return false }
        }
        return true
    }

    /// Words after each ADS opcode; anything else is a tag id.
    private static let argumentCounts: [Int: Int] = [
        0x1070: 2, 0x1330: 2, 0x1350: 2, 0x1360: 2, 0x1370: 2, 0x1520: 5,
        0x2005: 4, 0x2010: 3, 0x3020: 1, 0x4000: 3, 0xF200: 1,
    ]
}
