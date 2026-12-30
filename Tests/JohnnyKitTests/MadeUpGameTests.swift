//
//  Johnny Castaway — writes the made-up game files to a folder, for UI tests
//  on machines that must not have the original ones.
//

import Foundation
import Testing

@Suite struct MadeUpGameTests {
    private static let folder = ProcessInfo.processInfo.environment["JC_WRITE_MADE_UP_GAME"]

    @Test(.enabled(if: folder != nil)) func isWritten() throws {
        let game = SyntheticGame()
        _ = try game.gameFiles()
        try game.write(to: URL(fileURLWithPath: Self.folder!))
    }
}
