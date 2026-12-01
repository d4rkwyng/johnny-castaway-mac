//
//  Johnny Castaway for iOS/iPadOS
//
//  Finds and imports the user-supplied RESOURCE.MAP / RESOURCE.001
//  (plus optional soundN.wav) into the app's Application Support.
//  Validation is the same as the Mac AssetLocator: stage, then parse
//  with ResourceLibrary before swapping into place, so a wrong or
//  corrupt file never replaces a working install. The README's MD5s are
//  reported (`matchesReferenceRelease`) but not enforced, exactly as on
//  the Mac, so localized releases still import.
//  GPL-3.0-or-later; see LICENSE.
//

import CryptoKit
import Foundation
import JohnnyEngine

public enum IOSAssets {

    public static let requiredFiles = ["RESOURCE.MAP", "RESOURCE.001"]

    /// MD5s of the reference release, from the README.
    static let referenceMD5 = [
        "RESOURCE.MAP": "374e6d05c5e0acd88fb5af748948c899",
        "RESOURCE.001": "8bb6c99e9129806b5089a39d24228a36",
    ]

    public static var installDirectory: URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("JohnnyCastaway")
    }

    /// Developer convenience / Files-app drop: <Documents>/ is also
    /// searched and promoted to Application Support on first sight.
    static var documentsDirectory: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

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
        if let docs = documentsDirectory, containsAssets(docs),
           (try? importFiles(from: requiredFiles.map { docs.appendingPathComponent($0) }
                + soundURLs(in: docs))) != nil {
            return installDirectory
        }
        return nil
    }

    static func soundURLs(in dir: URL) -> [URL] {
        (0..<25).map { dir.appendingPathComponent("sound\($0).wav") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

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
    @discardableResult
    public static func importFiles(from urls: [URL]) throws -> Bool {
        let fm = FileManager.default
        let staging = installDirectory.deletingLastPathComponent()
            .appendingPathComponent(".JohnnyCastaway-import-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        var matches = true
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
            if let ref = referenceMD5[name] {
                matches = matches && md5(of: dest) == ref
            }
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
        return matches
    }

    static func md5(of url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
