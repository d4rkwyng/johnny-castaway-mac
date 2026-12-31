//
//  Johnny Castaway for macOS — the screensaver view.
//
//  Implements the modern (Sonoma/Sequoia/Tahoe) legacyScreenSaver
//  survival kit, per the workarounds proven by the Aerial project:
//   - never rely on animateOneFrame/animationTimeInterval — ShowRunner
//     has a timer of its own and pushes pictures to the layer
//   - stopAnimation is never called in normal operation on Sonoma+, so
//     listen for com.apple.screensaver.willstop and exit(0)
//   - isPreview is unreliable; small frames are treated as previews
//   - each view (one per monitor, plus leaked stale instances) gets its
//     own show, with its own random choices
//

import AppKit
import CastawayEngine
import JohnnyKit
import ScreenSaver

@objc(JohnnyCastawayView)
public final class JohnnyCastawayView: ScreenSaverView {

    private var runner: ShowRunner?
    /// Set once something has been shown, to whether that was the sample
    /// island. Later starts are restarts (view re-shown, un-occluded) and skip
    /// the title picture, unless the game files have come or gone since.
    private var introPlayedForSample: Bool?
    /// On the sample island: how to add the game files.
    private var hint: NSView?
    private var soundPlayer: SoundPlayer?
    private var wasStarted = false
    /// The one view that is heard. Each display has its own show, and the
    /// sounds of two at once are only noise.
    private static weak var soundOwner: JohnnyCastawayView?
    private var occlusionObserver: NSObjectProtocol?

    /// True while the actual screensaver session runs (as opposed to the
    /// wallpaper-companion rendering of the very same view).
    private static var screensaverEngineRunning: Bool {
        !NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
    }

    private var treatAsPreview: Bool {
        // System Settings on Sonoma+ sometimes hands out isPreview=false
        // for the thumbnail; Aerial's width heuristic catches it.
        isPreview || frame.width < 400
    }

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layerContentsRedrawPolicy = .never  // or AppKit may clear the picture
        screen.colorSpace = { [weak self] in self?.window?.colorSpace?.cgColorSpace }

        animationTimeInterval = 1.0  // unused; ShowRunner has its own timer

        if !treatAsPreview {
            // legacyScreenSaver never tells us to stop on Sonoma+;
            // exit(0) when the system says the saver is going away.
            DistributedNotificationCenter.default().addObserver(
                self,
                selector: #selector(willStop(_:)),
                name: Notification.Name("com.apple.screensaver.willstop"),
                object: nil)
            // The same long-lived process can transition between the
            // muted wallpaper companion and the real screensaver.
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(saverDidStart(_:)),
                name: Notification.Name("com.apple.screensaver.didstart"),
                object: nil)
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(saverDidStop(_:)),
                name: Notification.Name("com.apple.screensaver.didstop"),
                object: nil)
        }
    }

    @objc private func saverDidStart(_ note: Notification) {
        soundPlayer?.isMuted = false
        guard runner != nil, introPlayedForSample == true else { return }
        // This view may have been the desktop picture since before the game
        // files came.
        if loadAssets()?.isSample == false {
            stopShow()
            startShow()
        } else {
            showHint()
        }
    }

    @objc private func saverDidStop(_ note: Notification) {
        soundPlayer?.isMuted = true
        hint?.removeFromSuperview()
        hint = nil
    }

    @objc private func willStop(_ note: Notification) {
        stopShow()
        // Give the saved story and the sound a beat, then take the whole
        // appex down — the documented-but-broken teardown never comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            exit(0)
        }
    }

    private lazy var screen = PictureScreen(host: layer!)

    public override func layout() {
        super.layout()
        updateScreen()
        // Nothing else draws a still picture again.
        if treatAsPreview { screen.redraw() }
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateScreen()
    }

    private func updateScreen() {
        screen.scale = window?.backingScaleFactor
        screen.layoutChanged()
    }

    // MARK: - Animation lifecycle

    public override func startAnimation() {
        super.startAnimation()
        if treatAsPreview {
            showStaticPreview()
        } else if runner == nil {
            wasStarted = true
            startShow()
        }
    }

    /// Sonoma+ never calls stopAnimation when a saver is dismissed; it
    /// detaches the view and leaks it with the show still running —
    /// invisible, but audible and burning CPU. Stop the show whenever
    /// the system pulls the view off screen.
    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            stopShow()
        }
    }

    /// Same leak, second shape: the window stays attached but is ordered
    /// out or occluded (System Settings preview dismissed, display asleep).
    /// Restarts happen here (not viewWillMove) so `window` is set.
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer = occlusionObserver {
            NotificationCenter.default.removeObserver(observer)
            occlusionObserver = nil
        }
        // macOS 15 sometimes never calls startAnimation for a preview, which
        // then stayed black.
        if window != nil, treatAsPreview { showStaticPreview() }
        guard let window, !treatAsPreview else { return }
        if wasStarted, runner == nil {
            startShow()
        }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            if self.window?.occlusionState.contains(.visible) == true {
                if self.wasStarted, self.runner == nil { self.startShow() }
            } else {
                self.stopShow()
            }
        }
    }

    private func stopShow() {
        runner?.stop()
        runner = nil
        hint?.removeFromSuperview()
        hint = nil
        if Self.soundOwner === self { Self.soundOwner = nil }
    }

    public override func stopAnimation() {
        super.stopAnimation()
        stopShow()
    }

    deinit {
        if let observer = occlusionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - The show

    /// The game files, or the island that comes with the screensaver.
    private func loadAssets() -> InstalledAssets? {
        if let folder = AssetLocator.find(), let files = try? GameFiles(folder: folder) {
            return InstalledAssets(directory: folder, files: files)
        }
        return try? SampleIsland.load(from: Bundle(for: JohnnyCastawayView.self))
    }

    private func startShow() {
        guard let assets = loadAssets() else {
            showMissingAssetsMessage()
            return
        }
        let settings = SaverSettings()

        // Sonoma+ also runs this same view permanently as the desktop
        // wallpaper companion (hosted by WallpaperAgent). The hosting
        // window looks identical in-process either way, so the only
        // reliable signal that we're really screensaving is the
        // ScreenSaverEngine process / its didstart notification. Animate
        // as wallpaper, but never play audio under the user's desktop.
        if Self.soundOwner == nil { Self.soundOwner = self }
        let isHeard = settings.soundEnabled && Self.soundOwner === self
        let sound = isHeard ? SoundPlayer(folder: assets.directory) : nil
        sound?.isMuted = !Self.screensaverEngineRunning
        soundPlayer = sound

        let runner = ShowRunner(
            files: assets.files, sound: sound,
            story: assets.isSample ? .forSample() : StoryKeeper(defaults: settings.defaults ?? .standard),
            showsIntro: introPlayedForSample != assets.isSample
        ) { [weak self] picture in
            self?.screen.show(picture)
        }
        introPlayedForSample = assets.isSample
        screen.look = settings.look
        screen.scale = window?.backingScaleFactor
        self.runner = runner
        runner.restart()
        // Not on the desktop picture, which this view also is.
        if assets.isSample, Self.screensaverEngineRunning { showHint() }
    }

    /// Says for a while where the castaway is.
    private func showHint() {
        hint?.removeFromSuperview()
        let label = NSTextField(wrappingLabelWithString: AssetLocator.find() == nil
            ? "The castaway comes with the original 1992 screensaver. Add it in the Johnny Castaway app, or under Options…"
            : "The game files are damaged. Add them again in the Johnny Castaway app, or under Options…")
        label.isSelectable = false
        label.font = .systemFont(ofSize: 17, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        // The sky behind it is pale.
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.88).cgColor
        box.layer?.cornerRadius = 12
        for view in [box, label] { view.translatesAutoresizingMaskIntoConstraints = false }
        box.addSubview(label)
        addSubview(box)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18),
            box.topAnchor.constraint(equalTo: topAnchor, constant: 40),
            box.centerXAnchor.constraint(equalTo: centerXAnchor),
            box.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            box.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
        ])
        hint = box
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self, weak box] in
            guard let box, self?.hint === box else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 1
                box.animator().alphaValue = 0
            } completionHandler: { box.removeFromSuperview() }
        }
    }

    // MARK: - Preview / fallback content

    private func showStaticPreview() {
        // A cheap static card — never run the whole show inside
        // System Settings, where instances leak.
        if let assets = loadAssets() {
            screen.look = SaverSettings().look
            screen.scale = window?.backingScaleFactor
            let picture = assets.files.stillPicture()
            // A moment later: drawn as soon as the view has its window, it was
            // gone again on macOS 15.
            DispatchQueue.main.async { [weak self] in self?.screen.show(picture) }
        } else {
            showMissingAssetsMessage()
        }
    }

    /// Only if the sample can't be read either.
    private func showMissingAssetsMessage() {
        let text = "Johnny Castaway\n\nJohnny needs his game files.\nOpen the Johnny Castaway app,\nor click Options… here."
        let size = NSSize(width: 640, height: 480)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            rect.fill()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: 24, weight: .medium),
                .paragraphStyle: style,
            ]
            let str = NSAttributedString(string: text, attributes: attrs)
            let bounds = str.boundingRect(
                with: rect.size, options: [.usesLineFragmentOrigin])
            str.draw(in: NSRect(
                x: 0, y: (rect.height - bounds.height) / 2,
                width: rect.width, height: bounds.height))
            return true
        }
        DispatchQueue.main.async { [weak self] in
            self?.screen.clear()
            self?.layer?.contents = image
        }
    }

    // MARK: - Configure sheet

    public override var hasConfigureSheet: Bool { true }

    public override var configureSheet: NSWindow? {
        // The host may ask more than once before it shows the sheet.
        optionsSheet.refresh()
        return optionsSheet.window
    }

    private lazy var optionsSheet: ConfigureSheet = {
        let sheet = ConfigureSheet()
        sheet.onImport = { [weak self] in self?.gameFilesChanged() }
        sheet.onLookChange = { [weak self] in self?.screen.look = SaverSettings().look }
        return sheet
    }()

    /// Shows Johnny right after an import, instead of still asking for the files.
    private func gameFilesChanged() {
        if treatAsPreview {
            showStaticPreview()
        } else if wasStarted {
            stopShow()
            startShow()
        }
    }
}
