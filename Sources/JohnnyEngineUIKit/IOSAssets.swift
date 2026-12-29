//
//  Johnny Castaway for iOS/iPadOS
//
//  Finds and imports the user-supplied RESOURCE.MAP / RESOURCE.001
//  (plus optional soundN.wav) into the app's Application Support.
//  As on the Mac, files are staged and checked with
//  ResourceLibrary.playable before they are swapped into place, so a
//  wrong or corrupt file never replaces a working install. The README's
//  MD5s are not checked: localized releases have their own files.
//  GPL-3.0-or-later; see LICENSE.
//

import Foundation
import JohnnyEngine

/// A checked install: the folder and its parsed contents.
public struct InstalledAssets: Sendable {
    public let directory: URL
    public let library: ResourceLibrary
}

/// Picks files up in one go or one at a time. Selecting several files in
/// the Files picker is easy to miss, so a lone RESOURCE.MAP is kept until
/// its partner arrives.
public final class AssetImporter: @unchecked Sendable {

    public static let requiredFiles = ["RESOURCE.MAP", "RESOURCE.001"]

    public enum Outcome: Sendable {
        case installed(InstalledAssets)
        /// Kept what was picked; these are still to come.
        case needs([String])
    }

    public enum ImportError: LocalizedError {
        case nothingFound
        case zipped
        case unusable(String)
        case unreadable(String)
        public var errorDescription: String? {
            switch self {
            case .nothingFound:
                return "There's no RESOURCE.MAP or RESOURCE.001 in what you chose."
            case .zipped:
                return "That's a zip file. Tap it in the Files app to open it up, then choose the folder that appears."
            case .unusable(let message): return message
            case .unreadable(let name):
                return "\(name) couldn't be read. If it's in iCloud Drive, check that you're online and try again."
            }
        }
    }

    public let installDirectory: URL
    private let pendingDirectory: URL
    private let fm = FileManager.default

    public init(installDirectory: URL, pendingDirectory: URL) {
        self.installDirectory = installDirectory
        self.pendingDirectory = pendingDirectory
    }

    public convenience init() {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.init(
            installDirectory: support.appendingPathComponent("JohnnyCastaway"),
            pendingDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("JohnnyCastaway-pending"))
    }

    /// The current install, or nil when there is none that can play.
    public func load() -> InstalledAssets? {
        (try? ResourceLibrary.playable(directory: installDirectory))
            .map { InstalledAssets(directory: installDirectory, library: $0) }
    }

    /// Required files already picked in an unfinished import.
    public var pendingFiles: [String] {
        Self.requiredFiles.filter {
            fm.fileExists(atPath: pendingDirectory.appendingPathComponent($0).path)
        }
    }

    public func discardPending() { try? fm.removeItem(at: pendingDirectory) }

    /// Imports files and/or folders. Blocking (iCloud files may have to
    /// download first), so call it off the main thread. Security-scoped
    /// access is handled here; pass picker URLs directly.
    public func add(_ urls: [URL]) throws -> Outcome {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        let found = urls.flatMap { gameFiles(in: $0) }
        guard !found.isEmpty else {
            let zip = urls.contains { $0.pathExtension.lowercased() == "zip" }
            throw zip ? ImportError.zipped : ImportError.nothingFound
        }

        try fm.createDirectory(at: pendingDirectory, withIntermediateDirectories: true)
        for (name, url) in found {
            try copy(url, to: pendingDirectory.appendingPathComponent(name))
        }

        // Start from the current install, so sounds can be added later and
        // survive a re-import.
        let parent = installDirectory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".JohnnyCastaway-import-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: staging) }
        if fm.fileExists(atPath: installDirectory.path) {
            try fm.copyItem(at: installDirectory, to: staging)
        } else {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        }
        for item in try fm.contentsOfDirectory(at: pendingDirectory, includingPropertiesForKeys: nil) {
            let dest = staging.appendingPathComponent(item.lastPathComponent)
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: item, to: dest)
        }

        let missing = Self.requiredFiles.filter {
            !fm.fileExists(atPath: staging.appendingPathComponent($0).path)
        }
        if !missing.isEmpty { return .needs(missing) }

        let library: ResourceLibrary
        do {
            library = try ResourceLibrary.playable(directory: staging)
        } catch {
            // Replacing a set one file at a time: a new file next to the old
            // partner doesn't fit, so wait for its own partner.
            let picked = pendingFiles
            if picked.count == 1 {
                return .needs(Self.requiredFiles.filter { !picked.contains($0) })
            }
            discardPending()
            throw ImportError.unusable(EngineError.importMessage(for: error))
        }

        if fm.fileExists(atPath: installDirectory.path) {
            _ = try fm.replaceItemAt(installDirectory, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: installDirectory)
        }
        discardPending()
        return .installed(InstalledAssets(directory: installDirectory, library: library))
    }

    // MARK: - Finding files

    /// The canonical name for a game file, or nil. Device storage is
    /// case-sensitive and DOS-era copies are often lowercase.
    static func canonicalName(_ fileName: String) -> String? {
        let upper = fileName.uppercased()
        if requiredFiles.contains(upper) { return upper }
        guard upper.hasPrefix("SOUND"), upper.hasSuffix(".WAV"),
              let n = Int(upper.dropFirst(5).dropLast(4)), (0..<25).contains(n) else { return nil }
        return "sound\(n).wav"
    }

    /// Game files at `url`: itself, or in the folder and up to two levels
    /// below. The first match for a name wins, nearest folder first.
    private func gameFiles(in url: URL) -> [(name: String, url: URL)] {
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return Self.canonicalName(url.lastPathComponent).map { [($0, url)] } ?? []
        }
        var found: [String: URL] = [:]
        var level = [url]
        for _ in 0...2 {
            var next: [URL] = []
            for dir in level {
                let items = (try? fm.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
                for item in items.sorted(by: { $0.path < $1.path }) {
                    let real = Self.withoutCloudPlaceholder(item)
                    if let name = Self.canonicalName(real.lastPathComponent) {
                        if found[name] == nil { found[name] = real }
                    } else if !item.lastPathComponent.hasPrefix("."),
                              (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        next.append(item)
                    }
                }
            }
            // One folder with both files is the game; don't mix in others.
            if Self.requiredFiles.allSatisfy({ found[$0] != nil }) { break }
            level = next
        }
        return found.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    /// Files not downloaded yet can appear as ".NAME.icloud".
    static func withoutCloudPlaceholder(_ url: URL) -> URL {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return url }
        return url.deletingLastPathComponent()
            .appendingPathComponent(String(name.dropFirst().dropLast(7)))
    }

    /// Coordinated, so a file still in iCloud is downloaded first.
    private func copy(_ source: URL, to dest: URL) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error> = .failure(ImportError.unreadable(source.lastPathComponent))
        NSFileCoordinator().coordinate(
            readingItemAt: source, options: .withoutChanges, error: &coordinationError
        ) { url in
            result = Result {
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: url, to: dest)
            }
        }
        do { try result.get() } catch { throw ImportError.unreadable(source.lastPathComponent) }
    }
}
