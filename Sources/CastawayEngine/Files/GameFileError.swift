import Foundation

/// Why the game files could not be used. The text is meant for people.
public enum GameFileError: Error, Equatable, Sendable {
    /// The index file is not a `RESOURCE.MAP`.
    case notAnIndex
    /// The two files don't belong together, or one of them is cut off.
    case cutOff(String)
    /// Something inside a named entry makes no sense.
    case damaged(entry: String, reason: String)
    /// An entry the show can't do without is not there.
    case missing(String)
}

extension GameFileError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notAnIndex:
            return "This is not a RESOURCE.MAP file from the screensaver."
        case .cutOff(let what):
            return "The game files are incomplete: \(what) ends too early."
        case .damaged(let entry, let reason):
            return "The game files are damaged: \(entry) \(reason)."
        case .missing(let entry):
            return "The game files are incomplete: \(entry) is missing."
        }
    }
}
