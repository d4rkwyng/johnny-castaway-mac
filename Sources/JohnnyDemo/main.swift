//
//  Johnny Castaway for macOS — the windowed app.
//
//  JohnnyDemo [story]             the whole show (default)
//  JohnnyDemo scene <NAME> <n>    one scene, over and over
//  JohnnyDemo list                lists the scenes
//  JohnnyDemo --fullscreen        starts in fullscreen
//
//  Move the mouse over the window for the controls; H or ? shows the keys.
//

import AppKit
import CastawayEngine
import JohnnyKit

let arguments = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

let localAssets = URL(fileURLWithPath: "Assets")

func locateAssets() -> URL? {
    AssetLocator.find() ?? (AssetLocator.containsAssets(localAssets) ? localAssets : nil)
}

/// The island that plays until there are game files. `swift run` has no
/// bundle around it and takes the one in the repository.
func loadSample() -> InstalledAssets? {
    (try? SampleIsland.load(from: .main))
        ?? (try? SampleIsland.load(from: URL(fileURLWithPath: "ios/JohnnyCastaway/Sample")))
}

// Windowed launches (Finder double-click, `Johnny story`, --fullscreen) show
// the sample island without the files; CLI subcommands keep the terse failure.
let isWindowedLaunch = arguments.allSatisfy { $0.hasPrefix("-") || $0 == "story" }

let assetDir = locateAssets()
let gameFiles: GameFiles? = assetDir.flatMap { try? GameFiles(folder: $0) }
if gameFiles == nil, !isWindowedLaunch {
    fail("could not find RESOURCE.MAP/RESOURCE.001 (set JC_ASSET_DIR or put them in ./Assets)")
}

let positional = arguments.filter { !$0.hasPrefix("-") }
let startFullscreen = arguments.contains("--fullscreen")

/// The only scene to play, or nil for the whole show.
let onlyScene: SceneID?
switch positional.first {
case "scene" where positional.count == 3:
    guard let id = SceneID("\(positional[1]) \(positional[2])"), Show.allScenes.contains(id) else {
        fail("There is no scene \(positional[1]) \(positional[2]). `list` shows them all.")
    }
    onlyScene = id
case "list":
    Show.allScenes.forEach { print($0) }
    exit(0)
case "story", nil:
    onlyScene = nil
default:
    fail("""
    usage: JohnnyDemo [story] [--fullscreen]    the whole show
           JohnnyDemo scene <NAME> <number>     one scene, such as FISHING 1
           JohnnyDemo list                      the scenes there are
    """)
}

// MARK: - Picture

final class FrameView: NSView {
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never  // or AppKit may clear the picture
        screen.colorSpace = { [weak self] in self?.window?.colorSpace?.cgColorSpace }
    }

    private(set) lazy var screen = PictureScreen(host: layer!)

    override func layout() {
        super.layout()
        updateScreen()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateScreen()
    }

    private func updateScreen() {
        screen.scale = window?.backingScaleFactor
        screen.layoutChanged()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: On the sample island

    /// Takes game files dropped on the picture. Set only while there are none.
    var onURLsDropped: (([URL]) -> Void)? {
        didSet {
            if onURLsDropped == nil { unregisterDraggedTypes() } else { registerForDraggedTypes([.fileURL]) }
        }
    }

    // MARK: The mouse

    var onMouseMoved: (() -> Void)?
    var onMouseLeft: (() -> Void)?
    var onClick: (() -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self))
    }

    override func mouseMoved(with event: NSEvent) { onMouseMoved?() }
    override func mouseEntered(with event: NSEvent) { onMouseMoved?() }
    override func mouseExited(with event: NSEvent) { onMouseLeft?() }
    override func mouseDown(with event: NSEvent) { onClick?() }

    // MARK: Dropping files

    private func setHighlighted(_ on: Bool) {
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        layer?.borderWidth = on ? 4 : 0
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        setHighlighted(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { setHighlighted(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setHighlighted(false)
        let urls = sender.draggedFiles
        guard !urls.isEmpty, let onURLsDropped else { return false }
        onURLsDropped(urls)
        return true
    }
}

extension NSDraggingInfo {
    var draggedFiles: [URL] {
        draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}

// MARK: - The way from the sample island to the game files

/// Lies over the top of the picture. It is there at first, and later whenever
/// the mouse moves.
final class InvitationView: NSView {
    var onAdd: (() -> Void)?
    /// Out of the way, also for VoiceOver, while the import screen covers it.
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            if isCovered { isHidden = true } else { appear(for: 4) }
        }
    }
    private var hideTimer: Timer?
    private var isLeaving = false

    init() {
        super.init(frame: .zero)
        // Nearly solid: the sky behind it is pale, and would shine through.
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.88).cgColor
        layer?.cornerRadius = 12

        let text = NSTextField(wrappingLabelWithString: "The castaway comes with the original 1992 screensaver.")
        text.isSelectable = false
        text.font = .systemFont(ofSize: 13)
        text.textColor = .white
        let button = NSButton(title: "Add the Original Files…", target: self, action: #selector(add(_:)))
        button.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = NSStackView(views: [text, button])
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { hideTimer?.invalidate() }

    @objc private func add(_ sender: NSButton) { onAdd?() }

    func appear(for seconds: TimeInterval) {
        guard !isCovered else { return }
        // A short stay doesn't cut the first, long one off.
        let end = max(Date(timeIntervalSinceNow: seconds), hideTimer?.fireDate ?? .distantPast)
        hideTimer?.invalidate()
        if isLeaving || isHidden {
            isLeaving = false
            isHidden = false
            animator().alphaValue = 1
        }
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.disappear() }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    private func disappear() {
        hideTimer = nil
        // VoiceOver doesn't move the mouse.
        if NSWorkspace.shared.isVoiceOverEnabled { return }
        isLeaving = true
        NSAnimationContext.runAnimationGroup { _ in
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            // Unless the mouse has moved in the meantime.
            if let self, self.isLeaving { self.isHidden = true }
        }
    }
}

// MARK: - Import (drop target)

/// Asks for the game files: drop them, their folder or a zip anywhere in the
/// window, or click Choose Files…
final class SetupDropView: NSView {
    var onURLsDropped: (([URL]) -> Void)?
    var onBrowse: (() -> Void)?
    /// Back to the island, where there is one.
    var onBack: (() -> Void)? {
        didSet { backButton.isHidden = onBack == nil }
    }

    private let backButton = NSButton(title: "Back to the Island", target: nil, action: nil)
    private let dropZone = NSView()
    private let dropHint = NSTextField(labelWithString: SetupDropView.dropText)
    private let browseButton = NSButton(title: "Choose Files…", target: nil, action: nil)
    private static let dropText = "Drop the installer, the files, their folder or a zip here"

    /// While files are being copied and checked, nothing else can be chosen.
    var isBusy = false {
        didSet {
            browseButton.isEnabled = !isBusy
            backButton.isEnabled = !isBusy
            dropHint.stringValue = isBusy ? "Importing…" : Self.dropText
        }
    }

    init(frame: NSRect, notice: String?) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        // Always on black, so light mode's dark text would disappear.
        appearance = NSAppearance(named: .darkAqua)
        registerForDraggedTypes([.fileURL])

        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let title = NSTextField(labelWithString: "Welcome to Johnny Castaway")
        title.font = .boldSystemFont(ofSize: 20)
        title.textColor = .white
        title.alignment = .center

        let body = NSTextField(wrappingLabelWithString:
            "Johnny needs the original 1992 screensaver: its installer, "
            + "johnnycastaway.exe, or its files RESOURCE.MAP, RESOURCE.001 "
            + "and, for sound, SCRANTIC.SCR.")
        body.font = .systemFont(ofSize: 13)
        body.textColor = NSColor(white: 0.8, alpha: 1)
        body.alignment = .center
        body.preferredMaxLayoutWidth = 420

        // Why the files are asked for again, when an install went bad.
        let noticeLabel = NSTextField(wrappingLabelWithString: notice ?? "")
        noticeLabel.font = .systemFont(ofSize: 13, weight: .medium)
        noticeLabel.textColor = .systemOrange
        noticeLabel.alignment = .center
        noticeLabel.preferredMaxLayoutWidth = 420
        noticeLabel.isHidden = notice == nil

        dropHint.font = .systemFont(ofSize: 14, weight: .medium)
        dropHint.textColor = NSColor(white: 0.9, alpha: 1)
        dropHint.alignment = .center

        dropZone.wantsLayer = true
        dropZone.layer?.cornerRadius = 12
        dropZone.layer?.borderWidth = 1.5
        dropZone.layer?.borderColor = NSColor(white: 0.45, alpha: 1).cgColor

        dropHint.translatesAutoresizingMaskIntoConstraints = false
        dropZone.addSubview(dropHint)
        dropZone.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dropHint.centerXAnchor.constraint(equalTo: dropZone.centerXAnchor),
            dropHint.centerYAnchor.constraint(equalTo: dropZone.centerYAnchor),
            dropZone.widthAnchor.constraint(equalToConstant: 420),
            dropZone.heightAnchor.constraint(equalToConstant: 88),
        ])

        browseButton.target = self
        browseButton.action = #selector(browse(_:))
        browseButton.keyEquivalent = "\r"
        let help = NSButton(title: "How to Get the Files", target: self, action: #selector(openHelp(_:)))
        backButton.target = self
        backButton.action = #selector(goBack(_:))
        backButton.isHidden = true
        let buttons = NSStackView(views: [backButton, help, browseButton])
        buttons.orientation = .horizontal
        buttons.spacing = 12

        let stack = NSStackView(views: [icon, title, body, noticeLabel, dropZone, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 16
        stack.setCustomSpacing(10, after: icon)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -60),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func browse(_ sender: NSButton) { onBrowse?() }
    @objc private func goBack(_ sender: NSButton) { onBack?() }

    @objc private func openHelp(_ sender: NSButton) {
        NSWorkspace.shared.open(URL(string:
            "https://github.com/d4rkwyng/johnny-castaway-mac#you-must-supply-the-original-game-files")!)
    }

    private func setHighlighted(_ on: Bool) {
        dropZone.layer?.borderColor = (on ? NSColor.controlAccentColor
                                          : NSColor(white: 0.45, alpha: 1)).cgColor
        dropZone.layer?.backgroundColor = (on ? NSColor.controlAccentColor.withAlphaComponent(0.15)
                                              : NSColor.clear).cgColor
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isBusy else { return [] }
        setHighlighted(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setHighlighted(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setHighlighted(false)
        let urls = sender.draggedFiles
        guard !urls.isEmpty else { return false }
        onURLsDropped?(urls)
        return true
    }
}

// MARK: - Help overlay

final class HelpOverlay: NSVisualEffectView {
    /// The sample island has no story days to go through.
    init(hasStory: Bool) {
        super.init(frame: .zero)
        material = .hudWindow
        appearance = NSAppearance(named: .vibrantDark)
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12

        let title = NSTextField(labelWithString: "Keyboard Controls")
        title.font = .boldSystemFont(ofSize: 16)
        title.textColor = .labelColor

        var keys: [(String, String)] = [
            ("H or ?", "show / hide this help"),
            ("Space", "pause / resume"),
            ("Return", "advance one picture (while paused)"),
            ("- or +", "step speed down / up (0.25×–50×)"),
            ("M", "toggle 50× max speed"),
            ("S", "sound on / off"),
            ("D", "skip to the next story day (1–11)"),
            ("Shift-D", "go back to the previous story day"),
            ("T", "set date & time (holidays, night)"),
            ("C", "change the look of the picture"),
            ("F", "toggle fullscreen"),
            ("Q or Esc", "quit"),
        ]
        if !hasStory { keys.removeAll { $0.0 == "D" || $0.0 == "Shift-D" } }

        let grid = NSGridView(views: keys.map { key, desc in
            let k = NSTextField(labelWithString: key)
            k.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
            k.textColor = .labelColor
            let d = NSTextField(labelWithString: desc)
            d.font = .systemFont(ofSize: 13)
            d.textColor = .secondaryLabelColor
            return [k, d]
        })
        grid.columnSpacing = 18
        grid.rowSpacing = 6

        let stack = NSStackView(views: [title, grid])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            // A leading-aligned stack doesn't hold its right inset.
            grid.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -22),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

// MARK: - Date override prompt

/// Accessory for the T-key alert: a calendar and clock with holiday presets.
final class DateOverrideAccessory: NSView {
    let picker = NSDatePicker()
    /// The same date to type in, for a year that is far away.
    private let field = NSDatePicker()
    private let presets = NSPopUpButton()
    private var presetDates: [Date?] = [nil]

    init(initial: Date) {
        super.init(frame: .zero)

        picker.datePickerStyle = .clockAndCalendar
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.dateValue = initial
        picker.sizeToFit()
        field.datePickerStyle = .textFieldAndStepper
        field.datePickerElements = picker.datePickerElements
        field.dateValue = initial
        field.sizeToFit()
        field.frame.size.width += 8  // "PM" touches the edge otherwise
        for one in [picker, field] {
            one.target = self
            one.action = #selector(datePicked(_:))
        }

        presets.addItem(withTitle: "Presets")
        for preset in PretendDate.allCases {
            presets.addItem(withTitle: "\(preset.title) — \(preset.detail)")
            presetDates.append(preset.date)
        }
        presets.target = self
        presets.action = #selector(presetPicked(_:))
        presets.sizeToFit()

        presets.frame.origin = .zero
        field.frame.origin = NSPoint(x: 0, y: presets.frame.maxY + 8)
        picker.frame.origin = NSPoint(x: 0, y: field.frame.maxY + 8)
        frame = NSRect(
            x: 0, y: 0, width: max(picker.frame.width, field.frame.width, presets.frame.width), height: picker.frame.maxY)
        addSubview(picker)
        addSubview(field)
        addSubview(presets)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func presetPicked(_ sender: NSPopUpButton) {
        if let date = presetDates[sender.indexOfSelectedItem] {
            picker.dateValue = date
            field.dateValue = date
        }
    }

    @objc private func datePicked(_ sender: NSDatePicker) {
        picker.dateValue = sender.dateValue
        field.dateValue = sender.dateValue
    }
}

// MARK: - App

final class DemoAppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    let scene: SceneID?
    // Nil until they are imported. The sample island plays instead.
    var gameFiles: GameFiles?
    var setupView: SetupDropView? {
        didSet {
            updateHidden()
            coverInvitation()
        }
    }
    var invitation: InvitationView?
    /// While somebody comes ashore: starts the show that follows.
    var afterArrival: (() -> Void)?
    var isPlayingSample: Bool { gameFiles == nil && runner != nil }
    /// The scene from the command line, which only the game files have.
    var onlyScene: SceneID? { isPlayingSample ? nil : scene }
    // The story day persists across launches, like the real screensaver.
    let story = StoryKeeper(defaults: .standard)
    var window: NSWindow!
    var frameView: FrameView!
    var helpOverlay: HelpOverlay? {
        didSet { coverInvitation() }
    }
    let controls = ControlBar()
    var runner: ShowRunner?
    var sound: SoundPlayer?
    var hasSounds: Bool { sound?.hasSounds ?? false }
    var isMuted = UserDefaults.standard.bool(forKey: "soundOff")
    /// Minimized, or covered by other windows.
    var isWindowHidden = false
    var isImporting = false
    static let speedSteps: [Double] = [0.25, 0.5, 1, 2, 5, 10, 25, 50]
    var speed: Double = 1
    /// Pretend "now" is shifted by this much (T key) — previews holidays
    /// and night scenes without touching the persisted story day.
    var dateOverrideOffset: TimeInterval?
    /// Where that came from, if not from the calendar.
    var pretendDate: PretendDate?

    init(scene: SceneID?, gameFiles: GameFiles?) {
        self.scene = scene
        self.gameFiles = gameFiles
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let contentRect = NSRect(x: 0, y: 0, width: 640, height: 480)
        frameView = FrameView(frame: contentRect)
        frameView.screen.look = PictureLook.saved(in: .standard)

        window = NSWindow(
            contentRect: contentRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.contentView = frameView
        window.contentAspectRatio = NSSize(width: 4, height: 3)
        window.contentMinSize = NSSize(width: 480, height: 360)  // room for the list of keys
        window.collectionBehavior = [.fullScreenPrimary]
        window.center()
        setUpControls()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateTitle()

        NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.isWindowHidden = !self.window.occlusionState.contains(.visible)
            self.updateHidden()
        }

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKey(event) ?? event
        }

        if startFullscreen {
            window.toggleFullScreen(nil)
        }

        if let gameFiles, let assetDir {
            start(gameFiles, in: assetDir)
        } else {
            // Files that are there but don't load: say why we ask again.
            playSample(notice: locateAssets() == nil ? nil : ImportError.damagedInstallMessage)
        }
        showControls()  // so that everybody has seen them once
    }

    /// The show rests while the window is out of sight or asks for files.
    func updateHidden() {
        runner?.isHidden = isWindowHidden || setupView != nil
        if setupView != nil { controls.disappear(atOnce: true) } else if ControlBar.staysForAssistance { showControls() }
    }

    private func coverInvitation() { invitation?.isCovered = setupView != nil || helpOverlay != nil }

    // MARK: Controls

    private func setUpControls() {
        controls.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(controls)
        NSLayoutConstraint.activate([
            controls.centerXAnchor.constraint(equalTo: frameView.centerXAnchor),
            controls.bottomAnchor.constraint(equalTo: frameView.bottomAnchor, constant: -14),
            controls.widthAnchor.constraint(lessThanOrEqualTo: frameView.widthAnchor, constant: -16),
        ])
        controls.onAction = { [weak self] in self?.perform($0) }
        controls.makeMenu = { [weak self] in self?.makeControlMenu() ?? NSMenu() }
        controls.onAssistanceChange = { [weak self] in self?.showControls() }
        frameView.onMouseMoved = { [weak self] in
            self?.showControls()
            self?.invitation?.appear(for: 4)
        }
        frameView.onMouseLeft = { [weak self] in self?.controls.disappear() }
        frameView.onClick = { [weak self] in
            if self?.helpOverlay != nil { self?.toggleHelp() } else { self?.endArrival() }
        }
    }

    /// Not over the import screen or the list of keys.
    func showControls() {
        guard runner != nil, setupView == nil, helpOverlay == nil else { return }
        controls.appear()
    }

    private func perform(_ action: ControlBar.Action) {
        switch action {
        case .previousDay: changeDay(back: true)
        case .nextDay: changeDay(back: false)
        case .pause: togglePause()
        case .sound: toggleSound()
        case .speed:
            let next = ControlBar.speeds.firstIndex(of: speed).map { $0 + 1 } ?? 0
            // Asking for more speed also ends a pause.
            runner?.isPaused = false
            setSpeed(ControlBar.speeds[next % ControlBar.speeds.count])
        }
    }

    func togglePause() {
        runner?.isPaused.toggle()
        updateTitle()
        showControls()
    }

    func toggleSound() {
        guard hasSounds else {
            return chooseGameFiles(message: "The sounds are in the original screensaver: choose "
                + "johnnycastaway.exe or SCRANTIC.SCR.\nThe files sound0.wav to sound24.wav work too.")
        }
        isMuted.toggle()
        sound?.isMuted = isMuted
        UserDefaults.standard.set(isMuted, forKey: "soundOff")
        updateTitle()
        showControls()
    }

    /// What the iPhone has behind the same button, and what else has a key.
    private func makeControlMenu() -> NSMenu {
        func submenu(_ title: String, _ symbol: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.submenu = NSMenu()
            item.submenu?.items = items
            return item
        }
        var items: [NSMenuItem] = []
        if onlyScene == nil, afterArrival == nil {
            if !isPlayingSample {
                items.append(ActionItem("Start Story Over", symbol: "arrow.counterclockwise") { [weak self] in
                    self?.story.restart()
                    self?.restart()
                })
            }
            let today = ActionItem("Today", isOn: dateOverrideOffset == nil) { [weak self] in self?.pretend(nil) }
            let dates = PretendDate.allCases.map { date in
                ActionItem(date.title, isOn: pretendDate == date) { [weak self] in self?.pretend(date) }
            }
            let choose = ActionItem(
                "Choose a Date…", key: "t", isOn: dateOverrideOffset != nil && pretendDate == nil
            ) { [weak self] in self?.promptDateOverride() }
            items += [submenu("Pretend It's…", "calendar", [today] + dates + [.separator(), choose]), .separator()]
        }
        items.append(submenu("Look", "paintpalette", PictureLook.available.map { look in
            let item = ActionItem(look.title, isOn: look == frameView.screen.look) { [weak self] in self?.setLook(look) }
            item.toolTip = look.summary
            return item
        }))
        let isFull = window.styleMask.contains(.fullScreen)
        items += [
            ActionItem(
                isFull ? "Exit Full Screen" : "Enter Full Screen",
                symbol: isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", key: "f"
            ) { [weak self] in self?.window.toggleFullScreen(nil) },
            .separator(),
            isPlayingSample
                ? ActionItem("Add the Original Files…", symbol: "folder") { [weak self] in self?.showSetupUI() }
                : ActionItem("Import Game Files…", symbol: "folder") { [weak self] in self?.browseForAssets() },
            ActionItem("Keyboard Shortcuts", symbol: "keyboard", key: "h") { [weak self] in self?.toggleHelp() },
        ]
        let menu = NSMenu()
        menu.items = items
        return menu
    }

    private func pretend(_ date: PretendDate?) {
        pretendDate = date
        setDateOffset(date?.date?.timeIntervalSinceNow)
    }

    private func setDateOffset(_ offset: TimeInterval?) {
        dateOverrideOffset = offset
        runner?.dateOffset = offset
        restart()
    }

    // MARK: Without game files

    /// `notice` explains why the files are asked for again.
    func playSample(notice: String? = nil) {
        guard let sample = loadSample() else { return showSetupUI(notice: notice) }
        // Damaged files can be removed while the island already plays.
        leaveSample()
        closeSetupUI()
        start(sample.files, in: sample.directory, isSample: true)

        let invitation = InvitationView()
        invitation.onAdd = { [weak self] in self?.showSetupUI() }
        invitation.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(invitation)
        NSLayoutConstraint.activate([
            invitation.topAnchor.constraint(equalTo: frameView.topAnchor, constant: 14),
            invitation.centerXAnchor.constraint(equalTo: frameView.centerXAnchor),
            invitation.widthAnchor.constraint(lessThanOrEqualTo: frameView.widthAnchor, constant: -28),
        ])
        self.invitation = invitation
        invitation.appear(for: 15)
        frameView.onURLsDropped = { [weak self] urls in self?.importAssets(picked: urls) }
        if notice != nil { showSetupUI(notice: notice) }
    }

    /// Plays once, when the first game files take the island's place. A click
    /// or Esc skips it.
    private func playArrival(on island: InstalledAssets, then next: @escaping () -> Void) {
        start(island.files, in: island.directory, isSample: true, scene: .arrival)
        afterArrival = next
        runner?.onEnd = { [weak self] in self?.endArrival() }
        updateTitle()
    }

    func endArrival() {
        let next = afterArrival
        afterArrival = nil
        next?()
    }

    private func leaveSample() {
        invitation?.removeFromSuperview()
        invitation = nil
        frameView.onURLsDropped = nil
    }

    private func closeSetupUI() {
        guard setupView != nil else { return }
        setupView?.removeFromSuperview()
        setupView = nil
        window.makeFirstResponder(frameView)
        updateTitle()
    }

    // MARK: Import

    func showSetupUI(notice: String? = nil) {
        setupView?.removeFromSuperview()
        let setup = SetupDropView(frame: frameView.bounds, notice: notice)
        setup.autoresizingMask = [.width, .height]
        setup.onURLsDropped = { [weak self] urls in self?.importAssets(picked: urls) }
        setup.onBrowse = { [weak self] in self?.browseForAssets() }
        if runner != nil { setup.onBack = { [weak self] in self?.closeSetupUI() } }
        if helpOverlay != nil { toggleHelp() }
        frameView.addSubview(setup)
        setupView = setup
        window.title = "Welcome to Johnny Castaway"
    }

    func importAssets(picked urls: [URL]) {
        guard !isImporting else { return }
        isImporting = true
        // Dropped on the island: this shows that something is happening.
        if gameFiles == nil, setupView == nil { showSetupUI() }
        setupView?.isBusy = true
        // Off the main thread: files in iCloud have to download first.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> (URL, GameFiles, Bool) in
                let saverReady = try AssetLocator.importAssets(picked: urls)
                guard let dir = locateAssets() else { throw ImportError.missing("RESOURCE.MAP") }
                return (dir, try GameFiles(folder: dir), saverReady)
            }
            DispatchQueue.main.async { self.finishImport(result) }
        }
    }

    private func finishImport(_ result: Result<(URL, GameFiles, Bool), Error>) {
        isImporting = false
        setupView?.isBusy = false
        let isFirstImport = gameFiles == nil
        switch result {
        case .failure(let error):
            showImportError(ImportError.message(for: error))
        case .success(let (dir, files, saverReady)):
            let island = isPlayingSample ? loadSample() : nil
            leaveSample()
            gameFiles = files
            let play = { [weak self] in
                guard let self else { return }
                self.start(files, in: dir)
                // Later imports need a word only if the screensaver was left out.
                if AssetLocator.isSaverInstalled, isFirstImport || !saverReady {
                    // Not over the opening picture.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                        guard let self, self.gameFiles != nil, self.window.attachedSheet == nil else { return }
                        self.offerScreenSaver(ready: saverReady)
                    }
                }
            }
            if let island { playArrival(on: island, then: play) } else { play() }
            closeSetupUI()
        }
    }

    @objc func browseForAssets() {
        chooseGameFiles(message:
            "Choose johnnycastaway.exe, or the folder or zip with RESOURCE.MAP and RESOURCE.001")
    }

    func chooseGameFiles(message: String) {
        guard window.attachedSheet == nil, !isImporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.message = message
        panel.prompt = "Import"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            let urls = panel.urls
            // Let the panel finish closing: an alert can't attach before that.
            DispatchQueue.main.async { self.importAssets(picked: urls) }
        }
    }

    /// The app is playing now; point at the step people miss, which is
    /// choosing the screensaver in System Settings.
    func offerScreenSaver(ready: Bool) {
        let alert = NSAlert()
        if ready {
            alert.messageText = "Johnny is ready"
            alert.informativeText =
                "The screensaver is set up too. To use it, choose Johnny Castaway in "
                + "\(AppLinks.screenSaverPlace).\n\nMove the mouse over this window for the controls."
        } else {
            alert.messageText = "The screensaver still needs the files"
            alert.informativeText =
                "The app is ready, but macOS didn't allow a copy for the screensaver. "
                + "In \(AppLinks.screenSaverPlace), choose Johnny Castaway, click "
                + "Options… and import the same folder there."
        }
        alert.addButton(withTitle: AppLinks.settingsButton)
        alert.addButton(withTitle: "Not Now")
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(AppLinks.screenSaverSettings)
            }
        }
    }

    /// For copying the files to an iPhone or iPad.
    @objc func showGameFiles() {
        guard let dir = locateAssets() else { return }
        let sounds = (0..<25).map { dir.appendingPathComponent("sound\($0).wav") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        NSWorkspace.shared.activateFileViewerSelecting(
            AssetLocator.requiredFiles.map { dir.appendingPathComponent($0) } + sounds)
    }

    @objc func removeGameFiles() {
        guard window.attachedSheet == nil, !isImporting else { return }
        let alert = NSAlert()
        alert.messageText = "Remove the game files?"
        alert.informativeText =
            "This deletes the copies that the app and the screensaver use. The files you "
            + "imported them from are not touched. If you import them again, the story "
            + "goes on where it was."
        let remove = alert.addButton(withTitle: "Remove")
        remove.hasDestructiveAction = true
        remove.keyEquivalent = ""  // Return shouldn't delete anything
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.isImporting = true
            self.setupView?.isBusy = true
            // Off the main thread: macOS may ask about the screensaver's copy.
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try AssetLocator.removeImportedAssets() }
                DispatchQueue.main.async { self.finishRemoval(result) }
            }
        }
    }

    private func finishRemoval(_ result: Result<Void, Error>) {
        isImporting = false
        setupView?.isBusy = false
        if case .failure(let error) = result {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "The game files couldn't be removed"
            alert.informativeText = error.localizedDescription
                + "\n\nIf macOS asks whether Johnny Castaway may access data from other apps, "
                + "choose Allow: the screensaver keeps its copy there."
            alert.beginSheetModal(for: window)
            return
        }
        runner?.stop()
        runner = nil
        gameFiles = nil
        if helpOverlay != nil { toggleHelp() }
        playSample()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showGameFiles): return gameFiles != nil
        case #selector(browseForAssets): return !isImporting
        case #selector(removeGameFiles): return !isImporting && AssetLocator.hasImportedAssets
        case #selector(showNextDay), #selector(showPreviousDay):
            return gameFiles != nil && scene == nil
        case #selector(promptDateOverride):
            return runner != nil && afterArrival == nil && setupView == nil && onlyScene == nil
        case #selector(toggleHelp): return runner != nil && setupView == nil
        case #selector(chooseLook):
            item.state = item.representedObject as? String == frameView.screen.look.rawValue ? .on : .off
            return true
        default: return true
        }
    }

    func showImportError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Johnny can't use that"
        alert.informativeText = gameFiles == nil
            ? message : message + "\n\nThe files you already had are still in place."
        alert.beginSheetModal(for: window)
    }

    static let overrideFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, HH:mm"
        return formatter
    }()

    func updateTitle() {
        guard let runner, setupView == nil else { return }
        var title = "Johnny Castaway"
        if let onlyScene {
            title += " — \(onlyScene)"
        } else if afterArrival != nil {
            title += " — click to skip"
        } else if !isPlayingSample {
            title += " — day \(runner.storyDay)"
        }
        if let offset = dateOverrideOffset {
            title += " — pretending it's "
                + Self.overrideFormatter.string(from: Date().addingTimeInterval(offset))
        }
        if runner.isPaused { title += " (paused)" }
        if speed != 1 {
            let label = speed == speed.rounded() ? "\(Int(speed))" : "\(speed)"
            title += " (\(label)×)"
        }
        window.title = title

        controls.update(ControlBar.State(
            hasStory: onlyScene == nil && !isPlayingSample,
            day: afterArrival == nil ? runner.storyDay : nil,
            pretendDate: dateOverrideOffset.map {
                Self.overrideFormatter.string(from: Date().addingTimeInterval($0))
            },
            isPaused: runner.isPaused, speed: speed, sound: !hasSounds ? .missing : isMuted ? .off : .on))
    }

    func handleKey(_ event: NSEvent) -> NSEvent? {
        // Don't swallow keys headed for an alert or sheet: in the import
        // panel, Esc must cancel it and typing must not quit the app.
        if NSApp.modalWindow != nil || window.attachedSheet != nil || event.window !== window {
            return event
        }
        // Leave ⌘H, ⌘M and friends to the menus.
        if !event.modifierFlags.isDisjoint(with: [.command, .control, .option]) { return event }
        // While files are asked for, only window-level keys make sense.
        guard let runner, setupView == nil else {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "\u{1b}" where self.runner != nil:
                if !isImporting { closeSetupUI() }
                return nil
            case "f":
                window.toggleFullScreen(nil)
                return nil
            case "q", "\u{1b}":
                NSApp.terminate(nil)
                return nil
            default:
                return event
            }
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "\u{1b}" where afterArrival != nil:
            endArrival()
            return nil
        case "h", "?", "/":
            toggleHelp()
            return nil
        case " ":
            togglePause()
            return nil
        case "\r":
            if runner.isPaused { runner.step() }
            return nil
        case "m":
            setSpeed(speed == 1 ? 50 : 1)
            return nil
        case "-", "_":
            stepSpeed(by: -1)
            return nil
        case "+", "=":
            stepSpeed(by: 1)
            return nil
        case "s":
            toggleSound()
            return nil
        case "d":
            changeDay(back: event.modifierFlags.contains(.shift))
            return nil
        case "t":
            promptDateOverride()
            return nil
        case "c":
            setLook(frameView.screen.look.next)
            return nil
        case "f":
            window.toggleFullScreen(nil)
            return nil
        case "q", "\u{1b}":
            NSApp.terminate(nil)
            return nil
        default:
            return event
        }
    }

    func setSpeed(_ newSpeed: Double) {
        speed = newSpeed
        runner?.speed = newSpeed
        updateTitle()
        showControls()
    }

    @objc func chooseLook(_ item: NSMenuItem) {
        guard let look = (item.representedObject as? String).flatMap(PictureLook.init) else { return }
        setLook(look)
    }

    func setLook(_ look: PictureLook) {
        frameView.screen.look = look
        look.save(in: .standard)
    }

    /// -/+ keys: walk the speed ladder one step at a time.
    func stepSpeed(by direction: Int) {
        let steps = Self.speedSteps
        // Closest rung to the current speed (M can land us between rungs).
        let index = steps.indices.min(by: {
            abs(steps[$0] - speed) < abs(steps[$1] - speed)
        })!
        let next = min(max(index + direction, 0), steps.count - 1)
        setSpeed(steps[next])
    }

    @objc func toggleHelp() {
        if let overlay = helpOverlay {
            overlay.removeFromSuperview()
            helpOverlay = nil
            showControls()
            return
        }
        controls.disappear(atOnce: true)
        let overlay = HelpOverlay(hasStory: !isPlayingSample)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        frameView.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.centerXAnchor.constraint(equalTo: frameView.centerXAnchor),
            overlay.centerYAnchor.constraint(equalTo: frameView.centerYAnchor),
        ])
        helpOverlay = overlay
    }

    /// D and Shift-D: move Johnny's story to the next or the previous day
    /// (days 11 and 1 are neighbors) and restart the loop so the island
    /// reflects it immediately.
    func changeDay(back: Bool) {
        guard scene == nil, gameFiles != nil else { return }
        if afterArrival != nil { return endArrival() }

        if back { story.goBackADay() } else { story.skipToNextDay() }
        restart()
        showControls()
    }

    @objc func showNextDay() { changeDay(back: false) }
    @objc func showPreviousDay() { changeDay(back: true) }

    /// T key: run the island on a different date and time — see the
    /// holidays and night scenes without waiting for the real calendar.
    @objc func promptDateOverride() {
        guard onlyScene == nil, afterArrival == nil else { return }

        let alert = NSAlert()
        alert.messageText = "Set Date & Time"
        alert.informativeText =
            "Preview holiday decorations and night scenes by pretending "
            + "it's another date. The saved story day is not affected."
        let accessory = DateOverrideAccessory(
            initial: Date().addingTimeInterval(dateOverrideOffset ?? 0))
        alert.accessoryView = accessory
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Use Real Time")
        alert.addButton(withTitle: "Cancel")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            pretendDate = nil
            setDateOffset(accessory.picker.dateValue.timeIntervalSinceNow)
        case .alertSecondButtonReturn:
            pretend(nil)
        default:
            return
        }
    }

    func start(_ files: GameFiles, in folder: URL, isSample: Bool = false, scene sampleScene: SceneID? = nil) {
        runner?.stop()
        afterArrival = nil
        let sound = SoundPlayer(folder: folder)
        sound.isMuted = isMuted
        self.sound = sound
        let runner = ShowRunner(
            files: files, sound: sound, story: isSample ? .forSample() : story,
            scene: isSample ? sampleScene : scene
        ) { [weak self] picture in
            self?.frameView.screen.show(picture)
        }
        runner.speed = speed
        runner.dateOffset = dateOverrideOffset
        runner.onStoryChange = { [weak self] in self?.updateTitle() }
        self.runner = runner
        updateHidden()
        runner.restart()
    }

    func restart() {
        runner?.isPaused = false  // or the new session would stay hidden until Space
        runner?.restart()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @objc func showAbout() {
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        let credits = NSMutableAttributedString(
            string: """
            A native recreation of Screen Antics: Johnny Castaway \
            (© 1992 Sierra On-Line / Dynamix — not affiliated).
            Johnny himself comes with the original files.
            Open source under the MIT license.

            Made by d4rkwyng

            """,
            attributes: body)
        credits.append(NSAttributedString(
            string: "github.com/d4rkwyng/johnny-castaway-mac",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .link: AppLinks.repo,
            ]))
        credits.addAttribute(.paragraphStyle, value: centered,
                             range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            // Marketing version only: an empty build version suppresses the
            // "(build)" suffix next to "Version x.y.z".
            .version: "",
        ])
    }

    @objc func openRepo() { NSWorkspace.shared.open(AppLinks.repo) }
    @objc func reportIssue() { NSWorkspace.shared.open(AppLinks.newIssue) }
}

func buildMainMenu() -> NSMenu {
    let main = NSMenu()
    let appItem = NSMenuItem()
    main.addItem(appItem)

    let appMenu = NSMenu()
    appItem.submenu = appMenu
    appMenu.addItem(NSMenuItem(
        title: "About Johnny Castaway",
        action: #selector(DemoAppDelegate.showAbout), keyEquivalent: ""))
    appMenu.addItem(.separator())
    appMenu.addItem(NSMenuItem(
        title: "Hide Johnny Castaway",
        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
    appMenu.addItem(.separator())
    appMenu.addItem(NSMenuItem(
        title: "Quit Johnny Castaway",
        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

    let fileItem = NSMenuItem()
    main.addItem(fileItem)
    let fileMenu = NSMenu(title: "File")
    fileItem.submenu = fileMenu
    fileMenu.addItem(NSMenuItem(
        title: "Import Game Files…",
        action: #selector(DemoAppDelegate.browseForAssets), keyEquivalent: "o"))
    fileMenu.addItem(NSMenuItem(
        title: "Show Game Files in Finder",
        action: #selector(DemoAppDelegate.showGameFiles), keyEquivalent: ""))
    fileMenu.addItem(NSMenuItem(
        title: "Remove Game Files…",
        action: #selector(DemoAppDelegate.removeGameFiles), keyEquivalent: ""))
    fileMenu.addItem(.separator())
    fileMenu.addItem(NSMenuItem(
        title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))

    let viewItem = NSMenuItem()
    main.addItem(viewItem)
    let viewMenu = NSMenu(title: "View")
    viewItem.submenu = viewMenu
    for look in PictureLook.available {
        let item = NSMenuItem(
            title: look.title, action: #selector(DemoAppDelegate.chooseLook), keyEquivalent: "")
        item.representedObject = look.rawValue
        item.toolTip = look.summary
        viewMenu.addItem(item)
    }
    viewMenu.addItem(.separator())
    viewMenu.addItem(NSMenuItem(
        title: "Next Story Day", action: #selector(DemoAppDelegate.showNextDay), keyEquivalent: ""))
    viewMenu.addItem(NSMenuItem(
        title: "Previous Story Day", action: #selector(DemoAppDelegate.showPreviousDay), keyEquivalent: ""))
    viewMenu.addItem(NSMenuItem(
        title: "Set Date & Time…", action: #selector(DemoAppDelegate.promptDateOverride), keyEquivalent: ""))

    let windowItem = NSMenuItem()
    main.addItem(windowItem)
    let windowMenu = NSMenu(title: "Window")
    windowItem.submenu = windowMenu
    windowMenu.addItem(NSMenuItem(
        title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
    NSApp.windowsMenu = windowMenu

    let helpItem = NSMenuItem()
    main.addItem(helpItem)
    let helpMenu = NSMenu(title: "Help")
    helpItem.submenu = helpMenu
    helpMenu.addItem(NSMenuItem(
        title: "Keyboard Shortcuts",
        action: #selector(DemoAppDelegate.toggleHelp), keyEquivalent: ""))
    helpMenu.addItem(NSMenuItem(
        title: "Johnny Castaway on GitHub",
        action: #selector(DemoAppDelegate.openRepo), keyEquivalent: ""))
    helpMenu.addItem(NSMenuItem(
        title: "Report an Issue…",
        action: #selector(DemoAppDelegate.reportIssue), keyEquivalent: ""))
    NSApp.helpMenu = helpMenu
    return main
}

enum AppLinks {
    static let repo = URL(string: "https://github.com/d4rkwyng/johnny-castaway-mac")!
    /// macOS 26 moved screensavers into the Wallpaper pane; before macOS 13
    /// it was System Preferences.
    static var screenSaverSettings: URL {
        if #available(macOS 26, *) {
            return URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!
        }
        if #available(macOS 13, *) {
            return URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension")!
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.desktopscreeneffect")!
    }
    static var screenSaverPlace: String {
        if #available(macOS 26, *) { return "System Settings > Wallpaper > Screen Saver" }
        if #available(macOS 13, *) { return "System Settings > Screen Saver" }
        return "System Preferences > Desktop & Screen Saver"
    }
    static var settingsButton: String {
        if #available(macOS 13, *) { return "Open System Settings" }
        return "Open System Preferences"
    }
    static let newIssue = URL(string: "https://github.com/d4rkwyng/johnny-castaway-mac/issues/new")!
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.mainMenu = buildMainMenu()
let delegate = DemoAppDelegate(scene: onlyScene, gameFiles: gameFiles)
app.delegate = delegate
app.run()
