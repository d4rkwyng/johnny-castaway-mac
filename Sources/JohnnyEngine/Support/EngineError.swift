//
//  Johnny Castaway for macOS
//
//  Engine logic ported from 'Johnny Reborn' (jc_reborn),
//  Copyright (C) 2019 Jeremie GUILLAUME — GPL-3.0-or-later.
//  Swift port Copyright (C) 2026 the johnny-castaway-mac contributors.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//

import Foundation

extension EngineError {
    /// What to tell someone whose import failed. The raw descriptions name
    /// chunks and temporary paths, which help nobody pick the right files.
    public static func importMessage(for error: Error) -> String {
        switch error {
        case EngineError.fileNotFound:
            return "RESOURCE.MAP and RESOURCE.001 both need to be there."
        case is EngineError:
            return "These files aren't from Johnny Castaway, or they are damaged. "
                + "Other Sierra games use the same file names, so check that "
                + "yours come from the Johnny Castaway screensaver."
        case let error as CocoaError where error.code == .fileWriteOutOfSpace:
            return GameFileError.noSpace.localizedDescription
        default:
            return error.localizedDescription
        }
    }

    /// Shown when an earlier import no longer loads, so being asked for the
    /// files again doesn't come out of nowhere.
    public static let damagedInstallMessage =
        "The game files from last time are damaged. Please choose them again."
}

public enum EngineError: Error, CustomStringConvertible {
    case truncatedData(expected: Int, available: Int)
    case badMagic(expected: String, context: String)
    case badData(String)
    case resourceNotFound(String)
    case fileNotFound(String)
    /// Parsed fine, but these are not (all of) Johnny Castaway's resources.
    case notJohnnyCastaway(missing: String)

    public var description: String {
        switch self {
        case .truncatedData(let expected, let available):
            return "truncated data: needed \(expected) bytes, only \(available) available"
        case .badMagic(let expected, let context):
            return "'\(expected)' string not found while parsing \(context)"
        case .badData(let message):
            return message
        case .resourceNotFound(let name):
            return "resource \(name) not found"
        case .fileNotFound(let path):
            return "file not found: \(path)"
        case .notJohnnyCastaway(let missing):
            return "not a complete Johnny Castaway resource set (no \(missing))"
        }
    }
}
