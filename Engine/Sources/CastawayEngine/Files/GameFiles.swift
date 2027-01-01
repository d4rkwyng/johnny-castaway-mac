import Foundation

/// Everything the show needs from the two original game files, checked and
/// ready to use. Making one is the way to find out whether a pair of files is
/// good.
public final class GameFiles: Sendable {
    public static let indexName = "RESOURCE.MAP"
    public static let volumeName = "RESOURCE.001"
    /// Files of our own can have an opening that moves: part 1 of this scene,
    /// and part 2 for people who have seen it. The original has a still picture.
    static let titleScene = "TITLE"

    public let palette: [PaletteColor]

    let entryNames: [String]
    let reels: [String: Reel]
    let screenplays: [String: Screenplay]
    private let sheets: [String: SpriteSheet]
    private let backdrops: [String: Backdrop]

    /// - Throws: `GameFileError`, with a text fit to show to a person.
    public init(index: Data, volume: Data) throws {
        let archive = try Archive(index: [UInt8](index), volume: [UInt8](volume))
        entryNames = archive.names

        var reels: [String: Reel] = [:]
        var screenplays: [String: Screenplay] = [:]
        var sheets: [String: SpriteSheet] = [:]
        var backdrops: [String: Backdrop] = [:]
        for name in archive.names {
            let entry = { try ChunkedEntry(name: name, archive: archive) }
            switch name.split(separator: ".").last {
            case "TTM": reels[name] = try Reel(entry: entry())
            case "ADS": screenplays[name] = try Screenplay(entry: entry())
            case "BMP": sheets[name] = try Artwork.spriteSheet(from: entry())
            case "SCR": backdrops[name] = try Artwork.backdrop(from: entry())
            default: break
            }
        }
        palette = try Artwork.palette(from: ChunkedEntry(name: "JOHNCAST.PAL", archive: archive))
        self.reels = reels
        self.screenplays = screenplays
        for name in [IslandDay.fireSheet, IslandDay.farFireSheet] { sheets[name]?.glows = true }
        for name in [IslandDay.farSheet, IslandDay.farFireSheet] { sheets[name]?.isFar = true }
        self.sheets = sheets
        self.backdrops = backdrops
        try checkNothingIsMissing()
    }

    /// Reads the two files from a folder, whatever the case of their names.
    public convenience init(folder: URL) throws {
        let present = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        func contents(_ name: String) throws -> Data {
            guard let file = present.first(where: { $0.lastPathComponent.uppercased() == name }) else {
                throw GameFileError.missing(name)
            }
            return try Data(contentsOf: file)
        }
        try self.init(index: contents(Self.indexName), volume: contents(Self.volumeName))
    }

    public var hasMovingTitle: Bool { screenplays[SceneID(Self.titleScene, 1).fileName] != nil }
    /// Whether these are files with a whole day of their own, from getting up to
    /// going to bed. The original's have a story instead.
    var hasIslandDay: Bool { screenplays[IslandDay.fileName] != nil }

    func sprites(_ name: String) -> SpriteSheet? { sheets[name] }
    func backdrop(_ name: String) -> Backdrop? { backdrops[name] }
    func reel(_ name: String) -> Reel? { reels[name] }

    private func checkNothingIsMissing() throws {
        for name in Scenery.neededSheets + [Walker.sheetName] where sheets[name] == nil {
            throw GameFileError.missing(name)
        }
        for name in Scenery.neededBackdrops where backdrops[name] == nil {
            throw GameFileError.missing(name)
        }
        for scene in SceneCatalog.all.map(\.id) + Place.allCases.flatMap(\.waits).map(\.id) {
            guard let screenplay = screenplays[scene.fileName] else { throw GameFileError.missing(scene.fileName) }
            guard screenplay.part(scene.part) != nil else {
                throw GameFileError.damaged(entry: scene.fileName, reason: "has no part \(scene.part)")
            }
            for reel in screenplay.reels where reels[reel.name] == nil { throw GameFileError.missing(reel.name) }
        }
    }
}
