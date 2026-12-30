//
//  Johnny Castaway — finds the game files in whatever someone picked:
//  the files, a folder around them, or a zip. Shared by the Mac app, the
//  screensaver and the iPhone/iPad app.
//

import CastawayEngine
import Foundation

public enum ImportError: LocalizedError, Equatable {
    case nothingFound
    case missing(String)
    case installer
    case badZip(String)
    case unreadable(String)
    case noSpace

    public var errorDescription: String? {
        switch self {
        case .nothingFound:
            return "There's no RESOURCE.MAP or RESOURCE.001 in what you chose."
        case .missing(let name):
            return "\(name) is missing. Choose both files, or the folder they are in."
        case .installer:
            return "That's a program, with the game files packed inside it. "
                + "The guide on GitHub shows how to take them out on a computer."
        case .badZip(let name):
            return "\(name) couldn't be opened. Unzip it first, then choose the folder."
        case .unreadable(let name):
            return "\(name) couldn't be read. If it's in iCloud Drive, check that you're online and try again."
        case .noSpace:
            return "There isn't enough free space to copy the game files. Free some up and try again."
        }
    }

    /// What to tell someone whose import failed. The engine's own texts name
    /// entries inside the files, which help nobody pick the right ones.
    public static func message(for error: Error) -> String {
        switch error {
        case is GameFileError:
            return "These files aren't from Johnny Castaway, or they are damaged. "
                + "Other Sierra games use the same file names, so check that "
                + "yours come from the Johnny Castaway screensaver."
        case let error as CocoaError where error.code == .fileWriteOutOfSpace:
            return ImportError.noSpace.localizedDescription
        default:
            return error.localizedDescription
        }
    }

    /// Shown when an earlier import no longer loads, so being asked for the
    /// files again doesn't come out of nowhere.
    public static let damagedInstallMessage =
        "The game files from last time are damaged. Please choose them again."
}

public enum GameFileFinder {

    public static let required = ["RESOURCE.MAP", "RESOURCE.001"]

    /// Copies the game files found in `urls` into `folder`, under their
    /// proper names. Returns those names; one required file may be missing.
    /// Blocking: files still in iCloud are downloaded first.
    @discardableResult
    public static func collect(from urls: [URL], into folder: URL) throws -> [String] {
        var found: [String: Source] = [:]
        for url in urls {
            for (name, source) in try search(url) where found[name] == nil { found[name] = source }
        }
        guard !found.isEmpty else {
            throw urls.contains(where: holdsInstaller) ? ImportError.installer : .nothingFound
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, source) in found {
                try source.copy(to: folder.appendingPathComponent(name))
            }
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw ImportError.noSpace
        }
        return found.keys.sorted()
    }

    // MARK: - Names

    /// The proper name for a game file, or nil. Old copies are often
    /// lowercase, and browsers and Finder number repeated downloads
    /// ("RESOURCE (1).MAP", "RESOURCE 2.001", "RESOURCE-1.MAP").
    static func canonicalName(_ fileName: String) -> (name: String, isExact: Bool)? {
        let upper = fileName.uppercased()
        if required.contains(upper) { return (upper, true) }
        // String patterns, because Swift's Regex needs macOS 13.
        for name in required {
            let end = name.dropFirst("RESOURCE".count)
            if matches(upper, "RESOURCE( ?\\([0-9]{1,2}\\)|[ -][0-9]{1,2})\\\(end)") { return (name, false) }
        }
        guard matches(upper, "SOUND[0-9]{1,2}\\.WAV"),
              let n = Int(upper.dropFirst(5).dropLast(4)), n < 25 else { return nil }
        return ("sound\(n).wav", true)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
    }

    /// Files not downloaded yet can appear as ".NAME.icloud".
    static func withoutCloudPlaceholder(_ url: URL) -> URL {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return url }
        return url.deletingLastPathComponent()
            .appendingPathComponent(String(name.dropFirst().dropLast(7)))
    }

    private static func isZip(_ url: URL) -> Bool { url.pathExtension.lowercased() == "zip" }

    private static func isInstaller(_ name: String) -> Bool {
        ["exe", "scr"].contains((name as NSString).pathExtension.lowercased())
    }

    /// Only asked when there are no game files, to explain why.
    private static func holdsInstaller(_ url: URL) -> Bool {
        if isZip(url) {
            return ((try? openZip(url))?.entries ?? []).contains { isInstaller($0.path) }
        }
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return isInstaller(url.lastPathComponent) || inside.contains(where: isInstaller)
    }

    // MARK: - Searching

    private enum Source {
        case file(URL)
        case zipped(ZipArchive, ZipArchive.Entry, zip: String)

        func copy(to dest: URL) throws {
            switch self {
            case .file(let url):
                try coordinated(url) { try copyContents(of: $0, to: dest) }
            case .zipped(let archive, let entry, let zip):
                guard let data = try? archive.contents(of: entry) else { throw ImportError.badZip(zip) }
                try data.write(to: dest)
            }
        }
    }

    /// Copies what's in a file and nothing else. A real copy of a locked file
    /// is locked too and can't be replaced later, and one of a link is a link.
    static func copyContents(of file: URL, to dest: URL) throws {
        try? FileManager.default.removeItem(at: dest)
        try Data(contentsOf: file, options: .mappedIfSafe).write(to: dest)
    }

    /// The game files in one folder.
    private struct Listing {
        var files: [String: Source] = [:]
        private var exact: Set<String> = []
        var isComplete: Bool { required.allSatisfy { files[$0] != nil } }

        /// The proper name beats a numbered copy; otherwise the first wins.
        mutating func add(_ fileName: String, _ source: @autoclosure () -> Source) {
            guard let (name, isExact) = canonicalName(fileName),
                  files[name] == nil || (isExact && !exact.contains(name)) else { return }
            files[name] = source()
            if isExact { exact.insert(name) }
        }
    }

    /// One folder with both files is the game; don't mix in others.
    private static func choose(_ listings: [Listing]) -> [String: Source] {
        if let whole = listings.first(where: \.isComplete) { return whole.files }
        return listings.reduce(into: [:]) { all, one in all.merge(one.files) { first, _ in first } }
    }

    private static func search(_ url: URL) throws -> [String: Source] {
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue { return searchFolder(url) }
        if isZip(url) { return try searchZip(url) }
        var one = Listing()
        one.add(url.lastPathComponent, .file(url))
        return one.files
    }

    /// The folder and up to two levels below, nearest first. If the files
    /// aren't there but a zip is, looks inside the zip.
    private static func searchFolder(_ folder: URL) -> [String: Source] {
        var listings: [Listing] = []
        var zips: [URL] = []
        var level = [folder]
        for _ in 0...2 {
            var next: [URL] = []
            for dir in level {
                var listing = Listing()
                var below: [URL] = []
                for item in contents(of: dir) {
                    if isFolder(item) { below.append(item); continue }
                    listing.add(item.lastPathComponent, .file(item))
                    if isZip(item) { zips.append(item) }
                }
                // Sounds are often in a folder of their own next to the game.
                if listing.isComplete {
                    for item in below.flatMap(contents(of:)) where canonicalName(item.lastPathComponent)?
                        .name.hasPrefix("sound") == true {
                        listing.add(item.lastPathComponent, .file(item))
                    }
                    return listing.files
                }
                listings.append(listing)
                next += below
            }
            level = next
        }
        let files = choose(listings)
        if required.contains(where: { files[$0] != nil }) { return files }
        for zip in zips.prefix(20) where fileSize(zip) < 100 << 20 {
            if let inside = try? searchZip(zip), required.allSatisfy({ inside[$0] != nil }) { return inside }
        }
        return files
    }

    private static func contents(of dir: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .fileSizeKey])) ?? []
        return items.map(withoutCloudPlaceholder)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.path < $1.path }
    }

    private static func isFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        return values?.isDirectory == true && values?.isPackage != true
    }

    private static func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    private static func openZip(_ url: URL) throws -> ZipArchive {
        var archive: ZipArchive?
        try coordinated(url) { archive = try? ZipArchive(Data(contentsOf: $0, options: .mappedIfSafe)) }
        guard let archive else { throw ImportError.badZip(url.lastPathComponent) }
        return archive
    }

    private static func searchZip(_ url: URL) throws -> [String: Source] {
        let archive = try openZip(url)
        var folders: [String: Listing] = [:]
        for entry in archive.entries {
            // DOS-era tools wrote backslashes.
            var parts = entry.path.replacingOccurrences(of: "\\", with: "/")
                .split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            let name = parts.removeLast()
            // Finder adds "__MACOSX/._NAME" twins that hold no game data.
            guard parts.first != "__MACOSX", !name.hasPrefix("._") else { continue }
            folders[parts.joined(separator: "/"), default: Listing()]
                .add(name, .zipped(archive, entry, zip: url.lastPathComponent))
        }
        let nearestFirst = folders.sorted {
            ($0.key.split(separator: "/").count, $0.key) < ($1.key.split(separator: "/").count, $1.key)
        }
        return choose(nearestFirst.map(\.value))
    }

    /// Coordinated, so a file still in iCloud is downloaded first.
    private static func coordinated(_ url: URL, _ body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error> = .failure(ImportError.unreadable(url.lastPathComponent))
        NSFileCoordinator().coordinate(
            readingItemAt: url, options: .withoutChanges, error: &coordinationError
        ) { ready in result = Result { try body(ready) } }
        do { try result.get() } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw error
        } catch { throw ImportError.unreadable(url.lastPathComponent) }
    }
}
