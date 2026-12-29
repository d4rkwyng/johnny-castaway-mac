# Johnny Castaway for macOS

<p>
<a href="https://github.com/d4rkwyng/johnny-castaway-mac/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/d4rkwyng/johnny-castaway-mac?label=release"></a>
<a href="https://github.com/d4rkwyng/homebrew-tap/blob/main/Casks/johnny-castaway.rb"><img alt="Homebrew cask: d4rkwyng/tap/johnny-castaway" src="https://img.shields.io/badge/brew-d4rkwyng%2Ftap%2Fjohnny--castaway-orange"></a>
<img alt="macOS 12+" src="https://img.shields.io/badge/macOS-12%2B-blue">
<img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey">
<img alt="Signed and notarized" src="https://img.shields.io/badge/signed-notarized-brightgreen">
<a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/github/license/d4rkwyng/johnny-castaway-mac"></a>
</p>

A native Swift recreation of **Screen Antics: Johnny Castaway** — the classic
1992 Sierra On-Line / Dynamix screensaver — for macOS 12 and later, on Apple
silicon and Intel. Johnny lives on his tiny desert island, builds his raft over an
11-day story arc, fishes, gets visited by mermaids, and generally never
quite escapes.

This project is a from-scratch Swift port of the reverse-engineered engine,
rendering the original 640×480 pixel art crisply scaled on Retina displays,
packaged both as a `.saver` screensaver bundle and a windowed player app. An
[iPhone and iPad app](#iphone-and-ipad) is in the works.

## Status

The Mac app and screensaver are complete and released. The iPhone and iPad app
builds and runs from source, but isn't released yet.

- [x] Asset extraction & verification (`jctool verify`)
- [x] Resource layer (MAP/001 containers, RLE + LZW decompression, SCR/BMP/PAL/TTM/ADS parsers — byte-identical dumps vs. the reference C engine)
- [x] Software renderer + sprite export (`jctool extract --png`)
- [x] TTM animation interpreter (all 41 scripts play to completion)
- [x] ADS scene scheduler + sound
- [x] Island, walking, story progression (3-seed × 1M-tick soak tested)
- [x] Story choreography invariant tests (day gating, walk connectivity, scene-flag rules)
- [x] `.saver` bundle with Sonoma+ lifecycle workarounds
- [x] [Releases](https://github.com/d4rkwyng/johnny-castaway-mac/releases) — `.saver` + `.app` zips built by CI
- [x] Developer ID signed + notarized releases, Homebrew tap
- [x] iPhone and iPad app (build from source)
- [ ] iPhone and iPad release

## Install

**v0.2.6 and earlier need Apple silicon and macOS 14 or later.** Intel,
macOS 12 and 13, zip files and the **Choose Files…** button come with the next
release; v0.2.6 has **Choose Folder…** instead. To get them now, build from
source.

Recent Homebrew versions, seen on 7.0.12, refuse the tap until it is trusted.

```sh
brew trust --tap d4rkwyng/tap
brew install --cask d4rkwyng/tap/johnny-castaway
```

installs **both** the app and the screensaver. Launch **Johnny Castaway**
from Applications once — on first run it asks for your
RESOURCE.MAP/RESOURCE.001 ([see below](#you-must-supply-the-original-game-files)):
drag the files, their folder or a zip onto the window, or click
**Choose Files…**.
That single import provisions the screensaver too. Then select
**Johnny Castaway** in **System Settings → Screen Saver** (macOS 14 and 15,
**Show All** under "Other"; macOS 12, **System Preferences → Desktop & Screen
Saver**) or **System Settings → Wallpaper → Screen Saver**
(macOS 26 and later).

Screensaver only:

```sh
brew trust --tap d4rkwyng/tap
brew install --cask d4rkwyng/tap/johnny-castaway-saver
```

Then import the resource files via the saver's **Options…** sheet.

All zips (combined, app-only, saver-only) are on the
[latest release](https://github.com/d4rkwyng/johnny-castaway-mac/releases/latest)
(signed + notarized), or build from source:

```sh
./Scripts/build-app.sh --install     # → /Applications/Johnny Castaway.app
./Scripts/build-saver.sh --install   # → ~/Library/Screen Savers
```

## The app

Double-click it (or `swift run -c release JohnnyDemo` from the repo) and
Johnny does his thing in a window. Press **H** for the key reference:

| Key | Action |
|-----|--------|
| H or ? | show/hide help overlay |
| Space | pause / resume |
| Return | advance one frame while paused |
| − / + | step speed down / up (0.25×–50×) |
| M | toggle 50× max speed |
| D | skip to the next story day (1–11) |
| T | set date & time (preview holidays / night) |
| F | toggle fullscreen |
| Q / Esc | quit |

**File → Import Game Files…** replaces the files later, and **File → Show
Game Files in Finder** finds them, for example to copy them to an iPhone or
iPad. The File menu is newer than v0.2.6; until the next release, build from
source to get it.

Other modes:

```sh
swift run -c release JohnnyDemo --fullscreen   # start fullscreen
swift run -c release JohnnyDemo list           # list scenes
swift run -c release JohnnyDemo ads FISHING.ADS 1 --island
swift run -c release JohnnyDemo ttm MJJOG.TTM
```

## iPhone and iPad

`ios/JohnnyCastaway.xcodeproj` builds an app for iOS and iPadOS 17 or later.
It isn't released yet: open the project in Xcode, choose your team under
Signing & Capabilities, and run it on your device.

On first run it asks for the same two files. Choose them, the folder they
are in, or a zip, from the Files app. AirDrop and iCloud Drive both work for getting
them there. Tap the picture for the controls: pause, sound, next story day,
holidays and night, and changing the game files.

`Scripts/ios-ui-tests.sh "iPhone 17" Assets` runs the UI tests in a simulator.

## You must supply the original game files

The original artwork and animation scripts are **still copyrighted by
Sierra/Dynamix** and are not included in this repository. You need the two
resource files from an original copy of the screensaver:

| File         | Size (bytes) | MD5                                |
|--------------|--------------|------------------------------------|
| RESOURCE.MAP | 1,461        | `374e6d05c5e0acd88fb5af748948c899` |
| RESOURCE.001 | 1,175,645    | `8bb6c99e9129806b5089a39d24228a36` |

They ship with every release of the original product, including the 2005
re-release installer (`Setup.exe`, a Nullsoft installer), where they are
embedded as PE resources inside the bundled `Screen Antics.scr` (UPX-packed):

```sh
brew install sevenzip upx
7zz x Setup.exe -oextracted
cd extracted && upx -d "Screen Antics.scr"
7zz x "Screen Antics.scr" -opayload .rsrc/1043/RCDATA/SCREENANTICSMAPFILE .rsrc/1043/RCDATA/SCREENANTICSDATAFILE
cp payload/.rsrc/1043/RCDATA/SCREENANTICSMAPFILE  RESOURCE.MAP
cp payload/.rsrc/1043/RCDATA/SCREENANTICSDATAFILE RESOURCE.001
```

For development, drop them into `Assets/` at the repo root (gitignored).
The app imports them on first launch (drag & drop or Choose Files…);
the screensaver alone can import them through its **Options…** sheet.

### Sound

The resource containers hold no audio — the original played separate WAV
samples. Both the app and the saver look for `sound0.wav` … `sound24.wav`
next to RESOURCE.MAP and play them when present (the import copies them
too; the saver's Options… sheet has a "Play sounds" toggle). The same
files jc_reborn uses are in the
[JCOS repository](https://github.com/nivs1978/Johnny-Castaway-Open-Source/tree/master/JCOS/Resources).

## Building

The Mac app and screensaver need only the Xcode **Command Line Tools**. The
[iPhone and iPad app](#iphone-and-ipad) needs full Xcode.

```sh
swift build                            # engine + jctool
./Scripts/test.sh                      # synthetic-fixture tests (no assets needed)
JC_ASSET_DIR=Assets ./Scripts/test.sh  # full test suite against your resource files
swift run jctool verify Assets         # check your resource files
swift run jctool dump Assets           # list every resource
```

(`Scripts/test.sh` wraps `swift test` with the framework paths needed when
only the Command Line Tools are installed; with full Xcode, plain
`swift test` works too.)

## Credits

This port stands on the shoulders of the people who reverse-engineered the
Dynamix formats and engine behavior:

- [**jc_reborn**](https://github.com/jno6809/jc_reborn) (C/SDL2, GPL-3) — the
  primary reference for this port: TTM/ADS interpreters, walking, story logic.
- [**Johnny-Castaway-Open-Source (JCOS)**](https://github.com/nivs1978/Johnny-Castaway-Open-Source) (C#)
  — resource format parsing, sound files.
- [**castaway**](https://github.com/xesf/castaway) (JS) — DGDS format documentation.
- [**Johnny**](https://github.com/bailli/Johnny) (C++/SDL).
- [**Aerial**](https://github.com/JohnCoates/Aerial) — the canonical source of
  macOS screensaver lifecycle workarounds.

Original game © 1992–1993 Sierra On-Line / Dynamix. This project contains no
original assets and is not affiliated with Sierra, Dynamix, or Activision.

## License

[GPL-3.0](LICENSE) (inherited from jc_reborn, from which the engine logic is
ported).
