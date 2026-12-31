//
//  Johnny Castaway for macOS
//
//  Finds (and imports) the user-supplied RESOURCE.MAP / RESOURCE.001.
//  Search order:
//    1. $JC_ASSET_DIR (development)
//    2. the shared screensaver container's Application Support
//       (~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/
//        Data/Library/Application Support/JohnnyCastaway) — writable by
//       both the sandboxed saver and the demo app, so importing once
//       provisions both
//    3. the current process's Application Support/JohnnyCastaway
//

#if os(macOS)
import CastawayEngine
import Foundation

public enum AssetLocator {

    public static let requiredFiles = GameFileFinder.required

    /// The legacyScreenSaver sandbox container path (the saver runs
    /// inside it; other processes can write into it directly).
    public static var saverContainerDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers")
            .appendingPathComponent("com.apple.ScreenSaver.Engine.legacyScreenSaver")
            .appendingPathComponent("Data/Library/Application Support/JohnnyCastaway")
    }

    public static var processAppSupportDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("JohnnyCastaway")
    }

    public static func containsAssets(_ url: URL) -> Bool {
        requiredFiles.allSatisfy {
            FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
        }
    }

    /// Imports whatever someone picked or dropped: the files, a folder
    /// around them, or a zip. Returns whether the screensaver got its copy
    /// too, like `importAssets(from:)`.
    @discardableResult
    public static func importAssets(picked urls: [URL]) throws -> Bool {
        let staging = try gather(urls, acceptingSoundsAlone: containsAssets(processAppSupportDirectory))
        defer { try? FileManager.default.removeItem(at: staging) }
        return try importAssets(from: staging)
    }

    /// Collects the picked game files into a temporary folder. Sounds alone
    /// are enough only when there is a game to add them to.
    static func gather(_ urls: [URL], acceptingSoundsAlone: Bool = false) throws -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("JohnnyCastaway-\(UUID().uuidString)")
        do {
            var found = Set(try GameFileFinder.collect(from: urls, into: staging))
            // Only one of the two was picked: the other is usually next to it.
            for url in urls where !found.isSuperset(of: requiredFiles) {
                let folder = url.deletingLastPathComponent()
                guard fm.fileExists(atPath: url.path), containsAssets(folder) else { continue }
                found.formUnion(try GameFileFinder.collect(from: [folder], into: staging))
            }
            let isSoundOnly = found.isDisjoint(with: requiredFiles)
            if isSoundOnly, !acceptingSoundsAlone { throw ImportError.nothingFound }
            if !isSoundOnly, let missing = requiredFiles.first(where: { !found.contains($0) }) {
                throw ImportError.missing(missing)
            }
            return staging
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    /// Whether the screensaver is installed for this user or for everyone.
    public static var isSaverInstalled: Bool {
        [FileManager.SearchPathDomainMask.userDomainMask, .localDomainMask].contains { domain in
            FileManager.default.urls(for: .libraryDirectory, in: domain).contains {
                FileManager.default.fileExists(
                    atPath: $0.appendingPathComponent("Screen Savers/JohnnyCastaway.saver").path)
            }
        }
    }

    /// First directory containing both resource files, or nil.
    ///
    /// Our own Application Support is checked before the saver's
    /// container: reading another app's container is what makes macOS
    /// ask to "access data from other apps", so only go there when we
    /// have no copy of our own — and then cache the assets locally so
    /// it never has to ask again.
    public static func find() -> URL? {
        if let env = ProcessInfo.processInfo.environment["JC_ASSET_DIR"],
           containsAssets(URL(fileURLWithPath: env)) {
            return URL(fileURLWithPath: env)
        }

        let own = processAppSupportDirectory
        if containsAssets(own) { return own }

        // Inside the saver's sandbox these two are the same directory.
        let shared = saverContainerDirectory
        guard shared.standardizedFileURL != own.standardizedFileURL,
              containsAssets(shared) else { return nil }
        try? install(from: shared, into: own)
        return containsAssets(own) ? own : shared
    }

    /// Copies the resource files (and any soundN.wav next to them) from
    /// `source` into the process's own Application Support and, best
    /// effort, the saver container — one import provisions both the
    /// app and the screensaver.
    ///
    /// Each destination is staged and parsed before anything is
    /// replaced, so a failed import (missing or unparseable files)
    /// leaves the previous install untouched.
    ///
    /// Returns whether the screensaver got its copy too (macOS may refuse
    /// access to another app's data).
    @discardableResult
    public static func importAssets(from source: URL) throws -> Bool {
        try install(from: source, into: processAppSupportDirectory)
        let shared = saverContainerDirectory
        if shared.standardizedFileURL != processAppSupportDirectory.standardizedFileURL {
            // From our own copy, which is complete even if only sounds were added.
            do { try install(from: processAppSupportDirectory, into: shared) } catch { return false }
        }
        return true
    }

    /// Whether this process has an imported copy of its own.
    public static var hasImportedAssets: Bool { containsAssets(processAppSupportDirectory) }

    /// Deletes the imported copies, the screensaver's as well as our own.
    /// Blocking: macOS may ask for access to the screensaver's data first.
    public static func removeImportedAssets() throws {
        // The screensaver's first: if macOS refuses, everything stays. With
        // only ours gone, `find` would bring the files back at the next launch.
        try removeInstalls(at: [saverContainerDirectory, processAppSupportDirectory])
    }

    static func removeInstalls(at folders: [URL]) throws {
        for folder in folders {
            do {
                try FileManager.default.removeItem(at: folder)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                // Never imported there.
            }
        }
    }

    /// Stages the asset files from `source` into a temporary sibling of
    /// `dest`, validates them with `GameFiles`, then
    /// swaps the staged directory into place atomically. On any failure
    /// the staging directory is removed and `dest` is left as it was.
    ///
    /// Sounds that `dest` has and `source` doesn't are kept, and so is the
    /// game when `source` holds only sounds.
    ///
    /// No checksum check against the README's MD5s: those describe one
    /// specific release, while every original release (including
    /// localized ones) ships its own RESOURCE.MAP/RESOURCE.001. A full
    /// parse is what the engine actually needs and rejects corrupt or
    /// wrong files without rejecting legitimate variants.
    static func install(from source: URL, into dest: URL) throws {
        let fm = FileManager.default
        let parent = dest.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        // Same parent directory → same volume, so the final swap is a
        // single rename.
        let staging = parent.appendingPathComponent(
            ".\(dest.lastPathComponent)-import-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        try copyAssets(from: source, orFrom: dest, to: staging)
        _ = try GameFiles(folder: staging)

        if fm.fileExists(atPath: dest.path) {
            // Atomically exchange the two directories; the old install
            // ends up in `staging` and is removed by the defer.
            guard renamex_np(staging.path, dest.path, UInt32(RENAME_SWAP)) == 0 else {
                throw CocoaError(.fileWriteUnknown, userInfo: [
                    NSFilePathErrorKey: dest.path,
                    NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO),
                ])
            }
        } else {
            try fm.moveItem(at: staging, to: dest)
        }
    }

    private static func copyAssets(from source: URL, orFrom old: URL, to dest: URL) throws {
        func has(_ folder: URL, _ name: String) -> Bool {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path)
        }
        // Both game files come from the same place. Two halves don't fit.
        let isSoundOnly = !requiredFiles.contains { has(source, $0) }
        for name in requiredFiles {
            let folder = isSoundOnly ? old : source
            guard has(folder, name) else { throw ImportError.missing(name) }
            try GameFileFinder.copyContents(
                of: folder.appendingPathComponent(name), to: dest.appendingPathComponent(name))
        }
        for name in (0..<25).map({ "sound\($0).wav" }) {
            guard let folder = [source, old].first(where: { has($0, name) }) else { continue }
            try GameFileFinder.copyContents(
                of: folder.appendingPathComponent(name), to: dest.appendingPathComponent(name))
        }
    }
}
#endif
