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
    public private(set) var soundEnabled = true

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        layer.contentsGravity = .resizeAspect
        layer.magnificationFilter = .nearest   // crisp pixels, like the Mac saver
        isOpaque = true
    }

    public required init?(coder: NSCoder) { fatalError("not supported") }

    /// Starts (or restarts) the story from `assetDir`. Throws if the
    /// resource files can't be parsed.
    public func start(assetDir: URL, soundEnabled: Bool = true) throws {
        stop()
        let library = try ResourceLibrary(directory: assetDir)
        let clock = RealTimeClock()
        self.clock = clock
        self.soundEnabled = soundEnabled
        let player = soundEnabled ? IOSWavPlayer(directory: assetDir) : nil
        sound = player

        let engine = Engine(
            library: library, clock: clock, presenter: self, sound: player,
            rng: SeededRandom(),
            storyStore: UserDefaultsStoryStore(defaults: .standard))

        let skipIntro = introPlayed
        introPlayed = true
        generation += 1
        let gen = generation
        let t = Thread { [weak self] in
            do { try engine.storyPlay(skipIntro: skipIntro) }
            catch is EngineCancelled {}
            catch { NSLog("JohnnyCastaway: engine stopped: %@", String(describing: error)) }
            DispatchQueue.main.async {
                guard let self, self.generation == gen else { return }
                self.clock = nil
                self.thread = nil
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
    }

    /// Pause/resume without tearing the engine down (app backgrounding).
    public func setPaused(_ paused: Bool) { clock?.setPaused(paused) }

    public var isRunning: Bool { thread != nil }

    public func present(_ frame: [Pixel]) {
        let image = IOSFrameImage.make(frame)
        DispatchQueue.main.async { [weak self] in
            self?.layer.contents = image
        }
    }

    deinit { clock?.cancel() }
}
#endif
