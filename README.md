# Johnny Castaway for macOS

<p>
<a href="https://github.com/d4rkwyng/johnny-castaway-mac/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/d4rkwyng/johnny-castaway-mac?label=release"></a>
<a href="https://github.com/d4rkwyng/homebrew-tap/blob/main/Casks/johnny-castaway.rb"><img alt="Homebrew cask: d4rkwyng/tap/johnny-castaway" src="https://img.shields.io/badge/brew-d4rkwyng%2Ftap%2Fjohnny--castaway-orange"></a>
<img alt="macOS 12+" src="https://img.shields.io/badge/macOS-12%2B-blue">
<img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey">
<img alt="Signed and notarized" src="https://img.shields.io/badge/signed-notarized-brightgreen">
<a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/d4rkwyng/johnny-castaway-mac"></a>
</p>

A native Swift recreation of **Screen Antics: Johnny Castaway**, the 1992
Sierra On-Line / Dynamix screensaver, for macOS 12 and later on Apple silicon
and Intel. Johnny lives on a tiny desert island, fishes, builds his raft over
an 11-day story, gets visited by mermaids and never quite escapes.

It comes as a screensaver and as an app with a window, and shows the original
640×480 pixel art crisply on Retina displays. An
[iPhone and iPad app](#iphone-and-ipad) is in the works.

**Johnny needs your own copy of the original screensaver.**
[It isn't included.](#you-must-supply-the-original-game-files) Until you add
it, [an island of our own](#the-crabs-island) plays, where a crab spends its days:

<p align="center"><img src="docs/images/crab-dive.gif" width="640" alt="Pixel art animation: a crab dives from a palm into the sea, a gull lands on the palm and holds up a 3, and the crab comes ashore angry"></p>

[Install](#install) · [The crab's island](#the-crabs-island) ·
[Compared with the original](#compared-with-the-original) · [The app](#the-app) ·
[Original game files](#you-must-supply-the-original-game-files) ·
[iPhone and iPad](#iphone-and-ipad) · [Building](#building)

## Install

Needs macOS 12 or later, on Apple silicon or Intel. It is tested on macOS 12,
13, 14, 15 and 26 (12 and 13 on Intel only). Please
[report any problems](https://github.com/d4rkwyng/johnny-castaway-mac/issues).
v0.2.6 and earlier need Apple silicon and macOS 14.

Recent Homebrew versions, seen on 7.0.12, refuse the tap until it is trusted.

```sh
brew trust --tap d4rkwyng/tap
brew install --cask d4rkwyng/tap/johnny-castaway
```

This installs **both** the app and the screensaver. Then:

1. Open **Johnny Castaway** from Applications. The crab's island plays right away.
2. For Johnny, click **Add the Original Files…**, or drop your copy of the
   [original screensaver](#you-must-supply-the-original-game-files) on the window: its
   installer, its files, their folder or a zip. That sets up the screensaver too.
3. Choose **Johnny Castaway** as your screensaver:
   - macOS 26 and later: **System Settings → Wallpaper → Screen Saver**
   - macOS 14 and 15: **System Settings → Screen Saver**, then **Show All** under "Other"
   - macOS 13: **System Settings → Screen Saver**
   - macOS 12: **System Preferences → Desktop & Screen Saver**

Screensaver only:

```sh
brew trust --tap d4rkwyng/tap
brew install --cask d4rkwyng/tap/johnny-castaway-saver
```

The crab's island plays until you import the game files via the saver's
**Options…** sheet.

All zips (combined, app-only, saver-only) are on the
[latest release](https://github.com/d4rkwyng/johnny-castaway-mac/releases/latest)
(signed + notarized), or build from source:

```sh
./Scripts/build-app.sh --install     # → /Applications/Johnny Castaway.app
./Scripts/build-saver.sh --install   # → ~/Library/Screen Savers
```

## The crab's island

This is what plays until you add the original files. We drew it ourselves, in 16
colors, and made its sounds.

<table>
<tr>
<td width="33%"><img src="docs/images/crab-dolphins.png" alt="The crab watching three dolphins leap past the island"><br><sub>Dolphins going by</sub></td>
<td width="33%"><img src="docs/images/crab-rain.png" alt="The crab under a palm leaf while a small cloud rains on it alone"><br><sub>Its own private rain cloud</sub></td>
<td width="33%"><img src="docs/images/crab-friend.png" alt="The crab talking to a coconut with a face painted on it"><br><sub>A coconut to talk to</sub></td>
</tr>
<tr>
<td width="33%"><img src="docs/images/crab-sunset.png" alt="The crab and a purple crab side by side at sunset, with hearts above them"><br><sub>Sunset, trying to impress another crab</sub></td>
<td width="33%"><img src="docs/images/crab-night.png" alt="The crab waving beside its fire under the moon"><br><sub>A fire at night</sub></td>
<td width="33%"><img src="docs/images/crab-christmas.png" alt="The crab by a fire and a small Christmas tree at night"><br><sub>Christmas</sub></td>
</tr>
</table>

**Why a crab?** The original's pictures and sounds are still copyrighted, so they
can't come with the app. People without a copy had nothing to watch. Now there is an
island that can come with it. Johnny isn't ours to use, so somebody else lives there.

The crab's days are like Johnny's. It fishes, cooks, dives from the palm and tries to
win over someone who is never impressed. They are as long as his too, six hours of
light and two of night, when it mostly sleeps. The island has the same holidays. The
[project page](https://mindtricks.io/projects/johnny-castaway#the-crabs-island) has a
video with sound.

**Add the Original Files…** at the top of the app's window brings Johnny, and so does
dropping them on the picture. Move the mouse if the button has gone. A short scene then
shows his raft in the distance; click to skip it. **File → Remove Game Files…** gives the
island back to the crab.

**The same engine plays both.** The crab's pictures and scenes are packed in the
same kind of files as the original's, and the [engine](Engine) that plays Johnny plays
them too. It is our own, written from scratch in Swift.

## Compared with the original

Our engine isn't the original program, and it doesn't run it. It reads the original's
pictures and scene scripts and plays them itself. To find out how close it comes, we
measured recordings of the original, some of them eight hours long.

| | Original, in recordings | Ours |
|---|---|---|
| Speed | one building scene, timed on Windows 3.1 | within about 1% of it |
| Johnny's walk | a new picture every 122 to 126 ms | every 126 ms |
| Length of a session | about 1 to 10 minutes; two we timed took 5:15 and 5:28 | about 5 minutes on average |
| Day and night | 6 hours of light, 2 of night | the same |
| Story | 11 days, with the raft growing | the same pictures and raft sizes on every day |
| Holidays | 4, with decorations | the same 4 |
| Where the island is | its usual place in about half of the sessions | the same |
| Between sessions | a quick wipe to black | the same |
| Sounds | 5 scenes compared | the same ones in the same order, mostly within 0.3 seconds |

Some things differ:

- The original sometimes repeats a scene within a session. Ours doesn't.
- On Windows XP the original ran slower. Ours keeps the speed of Windows 3.1.
- Ours adds [four more looks](#the-looks), a play bar, other speeds and a pretend date.
  The original look at normal speed is what you get at first.

We haven't compared every scene with a recording. That a new day of the story waits until
you have seen the last one comes from [people who watched the original](https://johnny-castaway.com/story.html),
not from our measurements. The engine's own tests play all 51 scenes to the end.
[How each thing was measured](Engine/docs/decisions.md)

## The app

Double-click it (or `swift run -c release JohnnyDemo` from the repo) and
the show plays in a window.

Move the mouse over the window for a play bar like the one on iPhone and iPad:
go back or skip a day, pause, fast forward, sound, and a ⋯ menu with the dates,
the looks and full screen. The keys do the same and a little more. **H** lists
them. The crab's island has no story days, so D and Shift-D do nothing there.

| Key | Action |
|-----|--------|
| H or ? | show/hide help overlay |
| Space | pause / resume |
| Return | advance one picture while paused |
| − / + | step speed down / up (0.25×–50×) |
| M | toggle 50× max speed |
| S | sound on / off |
| D | skip to the next story day (1–11) |
| Shift-D | go back to the previous story day |
| T | set date & time (preview holidays / night) |
| C | change to [the next look](#the-looks) |
| F | toggle fullscreen |
| Q / Esc | quit |

### Your game files

**File → Import Game Files…** replaces the files later, and **File → Show
Game Files in Finder** finds them, for example to copy them to an iPhone or
iPad. **File → Remove Game Files…** deletes the app's and the screensaver's
copies.

Other modes:

```sh
swift run -c release JohnnyDemo --fullscreen   # start fullscreen
swift run -c release JohnnyDemo list           # list the scenes
swift run -c release JohnnyDemo scene FISHING 1   # one scene, over and over
```

### The looks

There are five looks. All are made from the original artwork, and Original is
what you get at first.

| Look | What it does |
|---|---|
| Original | the pixels of 1992, as they were drawn |
| Smooth Colors | areas filled with a checkerboard of two colors get the one shade in between |
| Crisp Edges | also turns stairs into slanted edges, and keeps every line as thick as it was drawn |
| Round Edges | the same with longer, rounder curves |
| Old Monitor | the original pixels with scan lines and the soft glow of a monitor of the time |

Change the look with C or in the View menu, for the screensaver in its
**Options…** sheet, and on iPhone and iPad under Look in the ⋯ menu. The last
three need a graphics chip that supports Metal, which every Mac that runs
macOS 12 has.

## You must supply the original game files

The original artwork and animation scripts are **still copyrighted by
Sierra/Dynamix** and are not included in this repository. You need your own
copy of the screensaver. Any of these will do:

- **The installer of the later Windows re-release**, `johnnycastaway.exe`
  (1,357,166 bytes, sometimes named `Setup.exe`). It holds the pictures and the
  sounds. Choose it as it is; there is nothing to unpack.
- **The installed screensaver**, from an old PC: RESOURCE.MAP, RESOURCE.001 and
  SCRANTIC.SCR (or SCRANTIC.EXE). The first two hold the pictures and the
  scripts, SCRANTIC.SCR the sounds. Choose all three, their folder or a zip.
- **RESOURCE.MAP and RESOURCE.001 alone.** Johnny then plays silently until you
  [add the sounds](#sound).

<details>
<summary>Version 0.4.1 and earlier can't read the programs. Take the files out first.</summary>

```sh
brew install sevenzip upx
7zz x johnnycastaway.exe -oextracted
cd extracted && upx -d "Screen Antics.scr"
7zz x "Screen Antics.scr" -opayload .rsrc/1043/RCDATA/SCREENANTICSMAPFILE .rsrc/1043/RCDATA/SCREENANTICSDATAFILE
cp payload/.rsrc/1043/RCDATA/SCREENANTICSMAPFILE  RESOURCE.MAP
cp payload/.rsrc/1043/RCDATA/SCREENANTICSDATAFILE RESOURCE.001
```

For sound in those versions, use the [separate sound files](#sound).

</details>

The app only reads these programs. It never runs them. The original 1992
floppy disk can't be used directly, because its installer has the files
compressed (their names end in `$`). Install it on an old PC or in an emulator
first.

These are the RESOURCE files of the 1993 disk and the later re-release:

| File         | Size (bytes) | MD5                                |
|--------------|--------------|------------------------------------|
| RESOURCE.MAP | 1,461        | `374e6d05c5e0acd88fb5af748948c899` |
| RESOURCE.001 | 1,175,645    | `8bb6c99e9129806b5089a39d24228a36` |

For development, drop them into `Assets/` at the repo root (gitignored), with
`johnnycastaway.exe` next to them to test that import too.
The app imports the files by drag & drop or with **Add the Original Files…**;
the screensaver alone can import them through its **Options…** sheet.

### Sound

The sounds are inside the original program, SCRANTIC.SCR, and in the
`johnnycastaway.exe` installer. Importing either one adds them. If you already have
RESOURCE.MAP and RESOURCE.001 in place, import just that file the same way; the
pictures stay.

Separate sound files work too: `sound0.wav` … `sound24.wav`, their folder or a
zip. The original has no 11 or 13, and a missing file just stays silent. The
screensaver's Options… sheet has a "Play sounds" toggle.

## iPhone and iPad

`ios/JohnnyCastaway.xcodeproj` builds Castaway, an app for iOS and iPadOS 18 or later.
It will be called Pocket Castaway on the App Store, and it isn't released yet. Until then,
open the project in Xcode, choose your team under Signing & Capabilities, and run it on
your device.

It opens with [the crab's island](#the-crabs-island), which `Scripts/make-sample.py`
draws. **Add the Original Files** brings
the [original screensaver](#you-must-supply-the-original-game-files) and Johnny
with it. Choose its installer, its files, the folder they are in, or a zip, from the
Files app. If [sound](#sound) is missing, add it later with the speaker button.
The app follows the device's silent mode. AirDrop and iCloud Drive both work for getting
them there. Tap the picture for the controls: previous and next story day, pause,
fast-forward (2×, 5×, 10×), sound, holidays and night, any date from a calendar, looks,
and changing or removing the game files. Without them, the island is the crab's again.

A new day of the story starts with that day's scene, so you don't miss it when you
only watch for a few minutes. On the Mac it comes at a random moment, as in the original.

`Scripts/ios-ui-tests.sh "iPhone 17" Assets` runs the UI tests in a simulator.

## New in 0.5.1

All of this is on the crab's island. Johnny's show hasn't changed.

- The sea brings the crab things to play with, such as a fan, a horn, a hat and a
  crystal ball. It also paints, rides a wave, plays hide and seek with its coconut
  friend and loses its dinner to a gull.
- The night has eight new scenes, so it repeats itself less.
- The crab moves better: its legs have knees, and its claws hold what it carries.
- Johnny's arrival, after you add the original files, takes about ten seconds
  instead of 39.
- Fixed: the crab disappeared for a few seconds at the end of some of its sleeping
  scenes, things it carried appeared or vanished in full view, and whales swam in
  front of the holiday decorations.

## New in 0.5.0

- **The crab's island.** The app and the screensaver now play something before
  you have the original files: an island we drew ourselves. A crab gets up, fishes,
  dives from the palm, cooks, tries to impress another crab and goes to bed, while
  the light goes from morning to night. [More about it](#the-crabs-island)
- **A play bar.** Move the mouse over the app's window to go back or skip a day,
  pause, fast forward, turn the sound off and change the look. The keys still work.
- S turns the app's sound on and off.
- **File → Remove Game Files…** deletes the app's and the screensaver's copies.
- More of the show matches the original:
  - Johnny also fishes at low tide, and low tide can come wherever the island is.
  - On three of the story's days, the island isn't always in the same place.
  - A new day of the story begins at 9 in the morning instead of at midnight.

The [releases](https://github.com/d4rkwyng/johnny-castaway-mac/releases) list what changed in
earlier versions. The engine has been our own since 0.4.0.

## Building

The Mac app and screensaver need only the Xcode **Command Line Tools**. The
[iPhone and iPad app](#iphone-and-ipad) needs full Xcode.

```sh
swift build                            # app, screensaver and shared code
./Scripts/test.sh                      # tests with made-up files
JC_ASSET_DIR=Assets ./Scripts/test.sh  # adds the tests that need your game files
md5 Assets/RESOURCE.*                  # compare with the table above
```

| Folder | What it is |
|---|---|
| [`Engine`](Engine) | reads the original files and plays the scenes and the story |
| `Sources/JohnnyKit` | shared by all three: runs the show, sound, the saved story, importing the files |
| `Sources/JohnnyDemo` | the Mac app |
| `Sources/JohnnySaver` | the screensaver |
| `ios` | the iPhone and iPad app, and the crab's island that all three play without the original files |

The engine is a Swift package of its own and knows nothing about the apps. Its
tests need full Xcode:

```sh
swift test --package-path Engine
CASTAWAY_GAME_FILES=$PWD/Assets swift test --package-path Engine -c release -Xswiftc -enable-testing
```

(`Scripts/test.sh` wraps `swift test` with the framework paths needed when
only the Command Line Tools are installed; with full Xcode, plain
`swift test` works too.)

## Credits

- [**jc_reborn**](https://github.com/jno6809/jc_reborn) by Jérémie Guillaume.
  Versions up to 0.3.0 of this app were a port of it, and Johnny came to the
  Mac thanks to that work.
- [**Johnny-Castaway-Open-Source (JCOS)**](https://github.com/nivs1978/Johnny-Castaway-Open-Source),
  [**castaway**](https://github.com/xesf/castaway) and
  [**Johnny**](https://github.com/bailli/Johnny), which those versions also
  drew on.
- [**MMPX**](https://casual-effects.com/research/McGuire2021PixelArt/index.html) by Morgan
  McGuire and Mara Gagiu, the method behind Crisp Edges.
- [**ScaleFX**](https://github.com/libretro/slang-shaders/tree/master/edge-smoothing/scalefx)
  by Sp00kyFox, the method behind Round Edges.
- [**Aerial**](https://github.com/JohnCoates/Aerial), for how to live with the
  quirks of macOS screensavers.

Original game © 1992–1993 Sierra On-Line / Dynamix. This project contains no
original assets and is not affiliated with Sierra, Dynamix, or Activision.

Johnny Castaway is built with a combination of AI models, under d4rkwyng's
direction, with tests before release.

## License

[MIT](LICENSE), and so is the engine. Versions up to 0.3.0 contain the port of
jc_reborn and stay under its license,
[GPL-3.0](https://github.com/d4rkwyng/johnny-castaway-mac/blob/v0.3.0/LICENSE).
