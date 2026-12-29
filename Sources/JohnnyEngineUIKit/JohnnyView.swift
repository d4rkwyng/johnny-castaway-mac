//
//  Johnny Castaway for iOS/iPadOS
//
//  Hosts the engine on its own thread and shows each presented frame as
//  the layer contents of a black, aspect-fit (letterboxed) view. Same
//  threading model as the Mac saver view: the engine paces itself and
//  pushes frames; the main thread only swaps layer.contents.
//  GPL-3.0-or-later; see LICENSE.
//

#if canImport(UIKit)
import UIKit
import JohnnyEngine

public final class JohnnyView: UIView, FramePresenter {

    private var clock: RealTimeClock?
    private var thread: Thread?
    private var generation = 0
    private var introPlayed = false
    private var sound: IOSWavPlayer?
    private var assets: InstalledAssets?
    private let storyStore = UserDefaultsStoryStore(defaults: .standard)

    /// Called on the main thread if the engine stops by itself.
    public var onFailure: ((Error) -> Void)?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.contentsGravity = .resizeAspect
        layer.magnificationFilter = .nearest   // crisp pixels, like the Mac saver
        isOpaque = true
    }

    public required init?(coder: NSCoder) { fatalError("not supported") }

    // MARK: - Settings

    public var isPaused = false {
        didSet {
            clock?.setPaused(isPaused)
            if isPaused { sound?.silence() }
        }
    }

    public var isMuted = false {
        didSet { sound?.setMuted(isMuted) }
    }

    /// Plays as if "now" were this much later: shows holidays and night
    /// scenes without touching the saved story day.
    public var dateOffset: TimeInterval? {
        didSet { if dateOffset != oldValue { restart() } }
    }

    public var hasSounds: Bool { (sound?.loadedSampleCount ?? 0) > 0 }
    public var storyDay: Int { max(storyStore.currentDay, 1) }
    public var isRunning: Bool { thread != nil }

    public func skipToNextDay() {
        storyStore.skipToNextDay()
        restart()
    }

    public func restartStory() {
        storyStore.restartStory()
        restart()
    }

    // MARK: - Engine

    public func start(_ assets: InstalledAssets) {
        self.assets = assets
        sound = IOSWavPlayer(directory: assets.directory)
        sound?.setMuted(isMuted)
        restart()
    }

    private func restart() {
        guard let assets else { return }
        stop()
        let clock = RealTimeClock()
        clock.setPaused(isPaused)
        self.clock = clock

        let store: StoryStateStore
        let dateProvider: @Sendable () -> Date
        if let offset = dateOffset {
            store = storyStore.previewCopy(on: Date().addingTimeInterval(offset))
            dateProvider = { Date().addingTimeInterval(offset) }
        } else {
            store = storyStore
            dateProvider = { Date() }
        }
        let engine = Engine(
            library: assets.library, clock: clock, presenter: self, sound: sound,
            rng: SeededRandom(), storyStore: store, dateProvider: dateProvider)

        let skipIntro = introPlayed
        introPlayed = true
        let gen = generation
        let t = Thread { [weak self] in
            var failure: Error?
            do { try engine.storyPlay(skipIntro: skipIntro) }
            catch is EngineCancelled {}
            catch { failure = error }
            DispatchQueue.main.async {
                guard let self, self.generation == gen else { return }
                self.clock = nil
                self.thread = nil
                if let failure { self.onFailure?(failure) }
            }
        }
        t.name = "JohnnyEngine"
        t.qualityOfService = .userInteractive
        t.start()
        thread = t
    }

    public func stop() {
        clock?.cancel()
        clock = nil
        thread = nil
        generation += 1
        sound?.silence()
    }

    public func present(_ frame: [Pixel]) {
        let image = IOSFrameImage.make(frame)
        DispatchQueue.main.async { [weak self] in
            self?.layer.contents = image
        }
    }

    deinit { clock?.cancel() }
}
#endif
