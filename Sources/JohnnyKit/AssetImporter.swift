//
//  Johnny Castaway for iOS/iPadOS
//
//  Finds and imports the user-supplied RESOURCE.MAP / RESOURCE.001
//  (plus optional soundN.wav) into the app's Application Support.
//  As on the Mac (AssetLocator), files are staged and checked with
//  the engine before they are swapped into place, so a
//  wrong or corrupt file never replaces a working install. The README's
//  MD5s are not checked: localized releases have their own files.
//

import CastawayEngine
import Foundation

/// A checked install: the folder and its parsed contents.
public struct InstalledAssets: Sendable {
    public let directory: URL
    public let files: GameFiles
    /// The island that comes with the app, not somebody's game files.
    public var isSample = false

    public init(directory: URL, files: GameFiles, isSample: Bool = false) {
        self.directory = directory
        self.files = files
        self.isSample = isSample
    }
}

/// Picks files up in one go or one at a time. Selecting several files in
/// the Files picker is easy to miss, so a lone RESOURCE.MAP is kept until
/// its partner arrives.
public final class AssetImporter: @unchecked Sendable {

    public static let requiredFiles = GameFileFinder.required

    public enum Outcome: Sendable {
        case installed(InstalledAssets)
        /// Kept what was picked; these are still to come.
        case needs([String])
    }

    /// These files aren't Johnny Castaway's, or can't be played.
    public struct UnusableFiles: LocalizedError {
        public let errorDescription: String?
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
        (try? GameFiles(folder: installDirectory))
            .map { InstalledAssets(directory: installDirectory, files: $0) }
    }

    /// Why the files are asked for again, when an earlier import no longer
    /// plays; nil when there was none.
    public var damagedInstallMessage: String? {
        isInstalled && load() == nil
            ? ImportError.damagedInstallMessage : nil
    }

    /// Required files already picked in an unfinished import.
    public var pendingFiles: [String] {
        Self.requiredFiles.filter {
            fm.fileExists(atPath: pendingDirectory.appendingPathComponent($0).path)
        }
    }

    /// Whether there is an earlier import to remove, even one that no longer plays.
    public var isInstalled: Bool { fm.fileExists(atPath: installDirectory.path) }

    /// Deletes the app's copies of the game files, the sounds included.
    public func removeInstall() throws {
        discardPending()
        if isInstalled { try fm.removeItem(at: installDirectory) }
    }

    public func discardPending() { try? fm.removeItem(at: pendingDirectory) }

    /// Imports files, folders or zips. Blocking (iCloud files may have to
    /// download first), so call it off the main thread. Security-scoped
    /// access is handled here; pass picker URLs directly.
    public func add(_ urls: [URL]) throws -> Outcome {
        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        do {
            try GameFileFinder.collect(from: urls, into: pendingDirectory)
            return try installPending()
        } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {
            throw ImportError.noSpace
        }
    }

    private func installPending() throws -> Outcome {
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

        let files: GameFiles
        do {
            files = try GameFiles(folder: staging)
        } catch {
            // Replacing a set one file at a time: a new file next to the old
            // partner doesn't fit, so wait for its own partner.
            let picked = pendingFiles
            if picked.count == 1 {
                return .needs(Self.requiredFiles.filter { !picked.contains($0) })
            }
            discardPending()
            throw UnusableFiles(errorDescription: ImportError.message(for: error))
        }

        if fm.fileExists(atPath: installDirectory.path) {
            _ = try fm.replaceItemAt(installDirectory, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: installDirectory)
        }
        discardPending()
        return .installed(InstalledAssets(directory: installDirectory, files: files))
    }
}
