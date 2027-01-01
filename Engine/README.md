# Castaway engine

Plays the 1992 "Johnny Castaway" screensaver from its two original data files,
`RESOURCE.MAP` and `RESOURCE.001`. It's a Swift package without dependencies,
for macOS 12 or later (Intel and Apple silicon) and iOS and iPadOS 15 or later.

The data files are not part of this repository and must never be added to it,
and neither must pictures made from them.

## Use

```swift
let files = try GameFiles(folder: folder)       // throws an error with a readable text
let show = Show(files: files, settings: settings, progress: savedProgress)

// After show.timeToNextUpdate seconds, with the time since the last call:
let changes = show.advance(by: seconds)
if changes.isPictureNew { layer.contents = show.picture.cgImage() }
if let number = changes.sounds.last { play(number) }

// When closing:
save(show.progress)                              // Codable
```

- The picture is 640 × 480, as palette numbers with 16 colors. `rgba()` and
  `cgImage()` convert it. On a Mac, give `cgImage` the window's color space in
  `ScreenColors`: that saves Core Animation from converting every picture.
- Both take `blendsDithering`, which shows checkerboards of two colors as the
  shade in between.
- `isPaused` stops time. Breaks of more than a quarter of a second between
  calls are left out, so nothing jumps after sleep.
- `ShowSettings` has sound, day and night, tide, decorations, wipes, and for tests a
  fixed scene or chapter. Changes to looks begin with the next session, or at
  once with `startNewSession()`.
- The same seed, clock and progress give the same show.
- `Show` belongs to one thread. `GameFiles` can be shared.

## How it's built

| Folder | What it does |
|---|---|
| `Files` | Reads the archive, unpacks it, decodes pictures. All checks on bad data are here and in `Scripts` |
| `Scripts` | Turns the two kinds of script into Swift values: `Reel` (animation) and `Screenplay` (scene rules) |
| `Stage` | The drawing surface, the island and the sea |
| `Playback` | Runs animation sections and scenes, and works out Johnny's walks |
| `Show` | Sessions, the story, settings, and `Show`, which the app talks to |

[docs/decisions.md](docs/decisions.md) explains choices that aren't obvious, and
[docs/sources.md](docs/sources.md) lists what was consulted.

## Tests

```bash
CASTAWAY_GAME_FILES=/path/to/folder swift test
```

Without the variable, tests that need the game files are skipped.

`castaway-tool` checks a pair of game files, times the scenes and writes
pictures to look at. Run `swift run castaway-tool` for its options.

`Scripts/check-island.sh`, one folder up, plays our own island and looks at every
picture for things that clip or come from nowhere.

## License

[MIT](LICENSE). It covers this code only. The game files belong to Sierra and
aren't part of this repository.
