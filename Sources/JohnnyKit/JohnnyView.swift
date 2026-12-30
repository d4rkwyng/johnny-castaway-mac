//
//  Johnny Castaway for iOS/iPadOS — shows Johnny, letterboxed in black
//  or filling a screen of nearly the same shape.
//

#if canImport(UIKit)
import CastawayEngine
import UIKit

public final class JohnnyView: UIView {
    private let story = StoryKeeper(defaults: .standard)
    private var runner: ShowRunner?
    private var sound: SoundPlayer?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.contentsGravity = .resizeAspect
        layer.magnificationFilter = .nearest   // crisp pixels, like the Mac saver
        isOpaque = true
        clipsToBounds = true
    }

    public required init?(coder: NSCoder) { fatalError("not supported") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        layer.contentsGravity = PictureFit.fills(bounds.size) ? .resizeAspectFill : .resizeAspect
    }

    public func start(_ assets: InstalledAssets) {
        runner?.stop()
        sound = SoundPlayer(folder: assets.directory)
        sound?.isMuted = isMuted
        let runner = ShowRunner(files: assets.files, sound: sound, story: story) { [weak self] picture in
            self?.layer.contents = picture
        }
        runner.isPaused = isPaused
        runner.blendsDithering = blendsDithering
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

    /// Shows dithered areas as smooth colors.
    public var blendsDithering = false {
        didSet { runner?.blendsDithering = blendsDithering }
    }

    /// Plays as if "now" were this much later: shows holidays and night
    /// scenes without touching the saved story day.
    public var dateOffset: TimeInterval? {
        didSet {
            guard dateOffset != oldValue else { return }
            runner?.dateOffset = dateOffset
            runner?.restart()
        }
    }

    public var hasSounds: Bool { sound?.hasSounds ?? false }
    public var storyDay: Int { story.progress.chapter }

    public func skipToNextDay() {
        story.skipToNextDay()
        runner?.restart()
    }

    public func goBackADay() {
        story.goBackADay()
        runner?.restart()
    }

    public func restartStory() {
        story.restart()
        runner?.restart()
    }
}
#endif
