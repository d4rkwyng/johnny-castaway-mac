// A small helper for people working on the engine. See the README.
import CastawayEngine
import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

let usage = """
    castaway-tool check <game folder>
        Says whether the two game files are good.
    castaway-tool timing <game folder> [seeds]
        Plays every scene and prints how long it takes.
    castaway-tool pictures <game folder> <output folder> [options]
        Writes PNG pictures. Options:
          --scene "MARY 3"   only this scene, over and over
          --chapter 4        this chapter of the story
          --seed 1           which run
          --from 0 --every 1 --count 12   when to take pictures, in seconds
          --night  --low-tide  --holiday christmas
          --sheet 4          one picture with all of them, 4 next to each other
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else { fail(usage) }
let command = arguments.removeFirst()
let gameFolder = URL(fileURLWithPath: arguments.removeFirst())

let files: GameFiles
do { files = try GameFiles(folder: gameFolder) } catch { fail(error.localizedDescription) }

/// A clock that starts at noon on a plain day and follows the show.
func plainClock() -> Show.Clock {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let start = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12))!
    return Show.Clock(calendar: calendar) { start }
}

@MainActor
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

switch command {
case "check":
    print("The game files are good.")

case "timing":
    let seeds = arguments.first.flatMap(UInt64.init) ?? 5
    for id in Show.allScenes {
        var lengths: [Int] = []
        for seed in 1...max(1, seeds) {
            var settings = ShowSettings()
            settings.showsIntro = false
            settings.fades = false
            settings.forcedScene = id
            let show = Show(files: files, seed: seed, settings: settings, clock: plainClock())
            var count = 0
            repeat {
                show.step()
                count += 1
            } while show.currentScene != nil
            lengths.append(count)
        }
        let seconds = lengths.map { Double($0) * 0.055 }
        print(id, String(format: "%.1f to %.1f s", seconds.min()!, seconds.max()!))
    }

case "pictures":
    #if canImport(ImageIO)
    guard let output = arguments.first else { fail(usage) }
    let folder = URL(fileURLWithPath: output)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    var settings = ShowSettings()
    settings.showsIntro = option("--scene") == nil && option("--chapter") == nil
    settings.forcedScene = option("--scene").flatMap(SceneID.init)
    settings.forcedChapter = option("--chapter").flatMap(Int.init)
    if arguments.contains("--night") { settings.light = .alwaysNight }
    if arguments.contains("--low-tide") { settings.tide = .low }
    if let name = option("--holiday") {
        guard let holiday = Holiday(rawValue: name) else {
            fail("Holidays: " + Holiday.allCases.map(\.rawValue).joined(separator: ", "))
        }
        settings.decoration = .always(holiday)
    }
    let show = Show(
        files: files, seed: option("--seed").flatMap(UInt64.init) ?? 1, settings: settings, clock: plainClock())

    let from = option("--from").flatMap(Double.init) ?? 0
    let every = option("--every").flatMap(Double.init) ?? 1
    let count = option("--count").flatMap(Int.init) ?? 12
    func write(_ image: CGImage?, _ name: String) {
        let file = folder.appendingPathComponent(name)
        guard let image, let writer = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
        else { fail("Could not write \(file.path).") }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { fail("Could not write \(file.path).") }
    }

    let columns = option("--sheet").flatMap(Int.init).map { max(1, $0) }
    let rows = (count + (columns ?? 1) - 1) / (columns ?? 1)
    let sheet = columns.flatMap {
        CGContext(data: nil, width: $0 * 480, height: rows * 360, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }

    var updates = 0
    for number in 0..<count {
        let due = Int((from + Double(number) * every) / 0.055) + 1
        while updates < due {
            show.step()
            updates += 1
        }
        if let sheet, let columns {
            if let image = show.picture.cgImage() {
                sheet.draw(image, in: CGRect(
                    x: number % columns * 480, y: (rows - 1 - number / columns) * 360, width: 478, height: 358))
            }
        } else {
            write(show.picture.cgImage(), String(format: "%04d.png", number))
        }
    }
    if let sheet {
        let name = option("--scene") ?? option("--chapter").map { "chapter \($0)" } ?? "show"
        write(sheet.makeImage(), name.replacingOccurrences(of: " ", with: "-") + ".png")
    }
    #else
    fail("Pictures can only be written on a Mac.")
    #endif

default:
    fail(usage)
}
