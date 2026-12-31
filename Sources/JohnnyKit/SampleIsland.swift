//
//  Johnny Castaway — the island before anyone has added the game files: our
//  own pictures and sounds, and nobody on it. Scripts/make-sample.py draws it.
//

import CastawayEngine
import Foundation

public enum SampleIsland {
    // Not called RESOURCE.MAP and RESOURCE.001, so that nobody takes them for
    // the original's.
    static let indexName = "SAMPLE.MAP"
    static let volumeName = "SAMPLE.001"

    /// Reads the copy inside an app or a screensaver.
    public static func load(from bundle: Bundle) throws -> InstalledAssets {
        guard let folder = bundle.url(forResource: "Sample", withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try load(from: folder)
    }

    /// Reads it from the folder that comes with the app.
    public static func load(from folder: URL) throws -> InstalledAssets {
        let files = try GameFiles(
            index: Data(contentsOf: folder.appendingPathComponent(indexName)),
            volume: Data(contentsOf: folder.appendingPathComponent(volumeName)))
        return InstalledAssets(directory: folder, files: files, isSample: true)
    }
}
