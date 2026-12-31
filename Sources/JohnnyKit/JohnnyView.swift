//
//  Johnny Castaway for iOS/iPadOS — shows Johnny, letterboxed in black
//  or filling a screen of nearly the same shape.
//

#if canImport(UIKit)
import CastawayEngine
import UIKit

public final class JohnnyView: UIView {
    private var story = StoryKeeper(defaults: .standard)
    private var runner: ShowRunner?
    private var sound: SoundPlayer?
    /// What plays once the castaway has arrived.
    private var awaited: InstalledAssets?
    /// Called when the arrival is over and the show begins.
    public var onArrivalEnd: (() -> Void)?
    private lazy var screen = PictureScreen(host: layer)

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        // The graphics chip is off limits in the background, so a new size
        // from there has to be drawn again.
        NotificationCenter.default.addObserver(
            self, selector: #selector(redraw), name: UIApplication.didBecomeActiveNotification, object: nil)
        isOpaque = true
        clipsToBounds = true
    }

    public required init?(coder: NSCoder) { fatalError("not supported") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        screen.scale = traitCollection.displayScale
        screen.fills = PictureFit.fills(bounds.size)
        screen.layoutChanged()
    }

    @objc private func redraw() { screen.redraw() }

    /// Whether the scene from `startArrival` is on.
    public var isArriving: Bool { awaited != nil }

    /// Shows how the castaway comes to the crab's island, once, and goes on
    /// with the show.
    public func startArrival(on island: InstalledAssets, then assets: InstalledAssets) {
        runner?.stop()
        awaited = assets
        story = StoryKeeper(defaults: .standard)
        sound = SoundPlayer(folder: island.directory)
        sound?.isMuted = isMuted
        let runner = ShowRunner(files: island.files, sound: sound, story: .forSample(), scene: .arrival) { [weak self] picture in
            self?.screen.show(picture)
        }
        runner.onEnd = { [weak self] in self?.endArrival() }
        runner.isPaused = isPaused
        runner.speed = speed
        self.runner = runner
        runner.restart()
    }

    /// Goes on with the show, if the arrival is on.
    public func endArrival() {
        guard let assets = awaited else { return }
        start(assets)
        onArrivalEnd?()
    }

    public func start(_ assets: InstalledAssets) {
        awaited = nil
        runner?.stop()
        story = assets.isSample ? .forSample() : StoryKeeper(defaults: .standard)
        sound = SoundPlayer(folder: assets.directory)
        sound?.isMuted = isMuted
        let runner = ShowRunner(files: assets.files, sound: sound, story: story) { [weak self] picture in
            self?.screen.show(picture)
        }
        // People look at a phone for minutes, not hours. The sample has no story.
        runner.playsStoryFirst = !assets.isSample
        runner.isPaused = isPaused
        runner.dateOffset = dateOffset
        runner.speed = speed
        self.runner = runner
        runner.restart()
    }

    public func stop() {
        runner?.stop()
        runner = nil
    }

    public var isPaused = false {
        didSet { runner?.isPaused = isPaused }
    }

    /// 1 is the original's speed.
    public var speed = 1.0 {
        didSet { runner?.speed = speed }
    }

    public var isMuted = false {
        didSet { sound?.isMuted = isMuted }
    }

    public var look: PictureLook {
        get { screen.look }
        set { screen.look = newValue }
    }

    /// Plays as if "now" were this much later: shows holidays and night
    /// scenes without touching the saved story day.
    public var dateOffset: TimeInterval? {
        didSet {
            guard dateOffset != oldValue else { return }
            endArrival()
            runner?.dateOffset = dateOffset
            runner?.restart()
        }
    }

    public var hasSounds: Bool { sound?.hasSounds ?? false }
    public var storyDay: Int { story.progress.chapter }

    public func skipToNextDay() {
        story.skipToNextDay()
        endArrival()
        runner?.restart()
    }

    public func goBackADay() {
        story.goBackADay()
        endArrival()
        runner?.restart()
    }

    public func restartStory() {
        story.restart()
        endArrival()
        runner?.restart()
    }
}
#endif
