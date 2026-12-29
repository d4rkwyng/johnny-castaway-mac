//
//  Johnny Castaway for iOS/iPadOS
//
//  Finds and imports the user-supplied RESOURCE.MAP / RESOURCE.001
//  (plus optional soundN.wav) into the app's Application Support.
//  Validation is the same as the Mac AssetLocator: stage, then parse
//  with ResourceLibrary before swapping into place, so a wrong or
//  corrupt file never replaces a working install. The README's MD5s are
//  NOT checked on iOS (they were only ever logged; dropping them keeps
//  CryptoKit out of the app, see the export-compliance answer).
//  GPL-3.0-or-later; see LICENSE.
//

import Foundation
import JohnnyEngine

public enum IOSAssets {

    public static let requiredFiles = ["RESOURCE.MAP", "RESOURCE.001"]

    public static var installDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("JohnnyCastaway")
    }

    #if DEBUG
    /// Developer convenience (Debug builds only): <Documents>/ is also
    /// searched and promoted to Application Support on first sight.
    static var documentsDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }
    #endif

    public static func containsAssets(_ url: URL) -> Bool {
        requiredFiles.allSatisfy {
            FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path)
        }
    }

    /// The directory holding a usable install, or nil (show the import screen).
    public static func find() -> URL? {
        if containsAssets(installDirectory),
           (try? ResourceLibrary(directory: installDirectory)) != nil {
            return installDirectory
        }
        #if DEBUG
        if let docs = documentsDirectory, containsAssets(docs),
           (try? importFiles(from: requiredFiles.map { docs.appendingPathComponent($0) }
                + soundURLs(in: docs))) != nil {
            return installDirectory
        }
        #endif
        return nil
    }

    #if DEBUG
    static func soundURLs(in dir: URL) -> [URL] {
        (0..<25).map { dir.appendingPathComponent("sound\($0).wav") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    #endif

    public enum ImportError: LocalizedError {
        case missing(String)
        case invalid(String)
        public var errorDescription: String? {
            switch self {
            case .missing(let n): return "\(n) was not selected. Choose both RESOURCE.MAP and RESOURCE.001."
            case .invalid(let m): return "These don't look like the Johnny Castaway resource files (\(m))."
            }
        }
    }

    /// Imports the picked files. Names are matched case-insensitively
    /// (DOS-era files are often lowercase). Security-scoped access is
    /// started/stopped here, so callers can pass picker URLs directly.
    public static func importFiles(from urls: [URL]) throws {
        let fm = FileManager.default
        let staging = installDirectory.deletingLastPathComponent()
            .appendingPathComponent(".JohnnyCastaway-import-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let lower = url.lastPathComponent.lowercased()
            let name: String
            if lower == "resource.map" { name = "RESOURCE.MAP" }
            else if lower == "resource.001" { name = "RESOURCE.001" }
            else if lower.hasPrefix("sound"), lower.hasSuffix(".wav") { name = lower }
            else { continue }
            let dest = staging.appendingPathComponent(name)
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: url, to: dest)
        }
        for name in requiredFiles
        where !fm.fileExists(atPath: staging.appendingPathComponent(name).path) {
            throw ImportError.missing(name)
        }
        do { _ = try ResourceLibrary(directory: staging) }
        catch { throw ImportError.invalid(String(describing: error)) }

        if fm.fileExists(atPath: installDirectory.path) {
            try fm.removeItem(at: installDirectory)
        }
        try fm.moveItem(at: staging, to: installDirectory)
    }
}
