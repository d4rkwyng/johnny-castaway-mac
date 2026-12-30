//
//  Johnny Castaway — keeps the show going: feeds it time, hands out its
//  pictures, plays its sounds and saves the story. The Mac app, the
//  screensaver and the iOS app each have one per view.
//

import CastawayEngine
import CoreGraphics
import Foundation

/// Use it from the main thread only.
public final class ShowRunner {
    /// The shortest sleep between updates. Only high speeds get down to it,
    /// and then several updates share one picture.
    private static let shortestSleep = 1.0 / 60

    private let files: GameFiles
    private let scene: SceneID?
    private let sound: SoundPlayer?
    private let story: StoryKeeper
    private let onPicture: (CGImage) -> Void

    /// Called when the story day may have changed.
    public var onStoryChange: (() -> Void)?

    private var show: Show?
    private var timer: Timer?
    private var lastTime = 0.0
    private var lastPicture: ShowPicture?
    private var colors: ScreenColors?
    /// How often the timer has fired, for tests.
    private(set) var wakeUps = 0
    /// The title picture comes once, before the first session.
    private var introIsDue: Bool
    /// The story as last read from or written to `story`.
    private var known = StoryProgress()

    /// `scene` plays only that scene, over and over.
    public init(
        files: GameFiles, sound: SoundPlayer?, story: StoryKeeper, scene: SceneID? = nil, showsIntro: Bool = true,
        onPicture: @escaping (CGImage) -> Void
    ) {
        self.files = files
        self.sound = sound
        self.story = story
        self.scene = scene
        introIsDue = showsIntro && scene == nil
        self.onPicture = onPicture
    }

    deinit { timer?.invalidate() }

    // MARK: - Controls

    public var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }
            if isPaused { sound?.silence() }
            updateTimer()
        }
    }

    /// Set while nobody can see the picture. The show rests, and goes on from
    /// there afterwards. Unlike a pause, it isn't anybody's choice.
    public var isHidden = false {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { sound?.silence() }
            updateTimer()
        }
    }

    public var speed = 1.0 {
        didSet { scheduleNextTick() }
    }

    /// Plays as if "now" were this much later, to see holidays and night
    /// scenes. The saved story stays as it is. Takes effect with `restart()`.
    public var dateOffset: TimeInterval?

    /// The color space of the display that shows the pictures, asked for every
    /// picture. Pictures in that space need no conversion on their way there.
    public var colorSpace: (() -> CGColorSpace?)?

    /// Shows the artwork's checkerboards of two colors as the shade in between.
    /// Changes the picture at once, also during a pause.
    public var blendsDithering = false {
        didSet {
            guard blendsDithering != oldValue, let lastPicture else { return }
            present(lastPicture)
        }
    }

    public var isRunning: Bool { show != nil }
    public var storyDay: Int { (show?.progress ?? story.progress).chapter }

    /// Begins a new session.
    public func restart() {
        sound?.silence()
        makeShow()
        updateTimer()
        onStoryChange?()
    }

    public func stop() {
        show = nil
        updateTimer()
        sound?.silence()
    }

    /// Moves on to the next picture that looks different, for stepping
    /// through a pause.
    public func step() {
        // At most about two seconds of the show; the sea never rests that long.
        for _ in 0..<40 {
            guard let show else { return }
            handle(show.step())
            if presentIfNew() { return }
        }
    }

    // MARK: - The show

    private func makeShow() {
        known = story.progress
        var settings = ShowSettings()
        settings.showsIntro = introIsDue
        settings.forcedScene = scene
        introIsDue = false
        let offset = dateOffset ?? 0
        // The holidays are Gregorian dates, whichever calendar the device uses.
        let clock = Show.Clock(calendar: Calendar(identifier: .gregorian)) {
            Date().addingTimeInterval(offset)
        }
        let progress = dateOffset == nil ? known : StoryKeeper.beginning(ofDay: known.chapter)
        show = Show(files: files, settings: settings, progress: progress, clock: clock)
    }

    private func updateTimer() {
        timer?.invalidate()
        timer = nil
        guard show != nil, !isPaused, !isHidden else { return }
        lastTime = ProcessInfo.processInfo.systemUptime
        // It never waits this long: each tick sets the time of the next.
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.002
        // Common modes: also while a menu or an alert is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        scheduleNextTick()
    }

    /// Sleeps until the next update is due.
    private func scheduleNextTick() {
        guard let timer, let show else { return }
        timer.fireDate = Date(timeIntervalSinceNow: max(show.timeToNextUpdate / speed, Self.shortestSleep))
    }

    private func tick() {
        wakeUps += 1
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastTime
        lastTime = now
        advance(by: elapsed)
        scheduleNextTick()
    }

    /// Moves on by real seconds; at a higher speed the show gets more of them.
    func advance(by elapsed: Double) {
        // A longer break was sleep or a stall, which isn't caught up on.
        var left = min(elapsed, Show.longestStep) * speed
        var hasMoved = false
        while left > 0, let show {
            let changes = show.advance(by: min(left, Show.longestStep))
            handle(changes)
            hasMoved = hasMoved || changes.isPictureNew
            left -= Show.longestStep
        }
        if hasMoved { presentIfNew() }
    }

    private func handle(_ changes: Show.Changes) {
        if let last = changes.sounds.last { sound?.play(last) }
        if changes.isPictureNew { syncStory() }
    }

    /// Most updates change nothing on the screen, so nothing has to be redrawn.
    @discardableResult
    private func presentIfNew() -> Bool {
        guard let picture = show?.picture, picture != lastPicture else { return false }
        return present(picture)
    }

    @discardableResult
    private func present(_ picture: ShowPicture) -> Bool {
        guard let image = picture.cgImage(colors: colors(for: picture)) else { return false }
        lastPicture = picture
        onPicture(image)
        return true
    }

    private func colors(for picture: ShowPicture) -> ScreenColors {
        let space = colorSpace?()
        if let colors, colors.palette == picture.palette, colors.blendsDithering == blendsDithering,
           space == nil || colors.space == space { return colors }
        let new = ScreenColors(palette: picture.palette, space: space, blendsDithering: blendsDithering)
        colors = new
        return new
    }

    // MARK: - The story

    /// Saves the story when it has moved on.
    ///
    /// Screensavers on several displays, the desktop picture and the Options
    /// sheet all share one story. So if somebody else has saved since, this
    /// show begins its next session from there.
    private func syncStory() {
        guard let progress = show?.progress, progress != known, dateOffset == nil, scene == nil else { return }
        let saved = story.progress
        let hasFinishedChapter = progress.isSeen && !known.isSeen && progress.chapter == saved.chapter
        if saved != known, !hasFinishedChapter {
            makeShow()
            show?.step()
        }
        known = show?.progress ?? progress
        story.progress = known
        onStoryChange?()
    }
}

extension GameFiles {
    /// A picture of the island with Johnny, for a preview that doesn't move.
    public func stillPicture(blendsDithering: Bool = false) -> CGImage? {
        var settings = ShowSettings()
        settings.showsIntro = false
        settings.wipes = false
        settings.forcedScene = SceneID("BUILDING", 1)
        let show = Show(files: self, seed: 1, settings: settings)
        for _ in 0..<40 { show.step() }
        let picture = show.picture
        return picture.cgImage(colors: ScreenColors(palette: picture.palette, blendsDithering: blendsDithering))
    }
}
