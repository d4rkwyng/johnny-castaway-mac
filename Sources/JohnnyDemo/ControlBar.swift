//
//  Johnny Castaway for macOS — the play bar at the bottom of the window, like
//  the one on iPhone and iPad. It comes when the mouse moves over the picture
//  and goes a few seconds later.
//

import AppKit
import JohnnyKit

final class ControlBar: NSView {
    enum Sound { case missing, off, on }

    enum Action { case previousDay, pause, speed, nextDay, sound }

    /// What the buttons and the day above them show.
    struct State {
        /// Not on the sample island, nor when only one scene plays.
        var hasStory = false
        /// Nil before the story has begun.
        var day: Int?
        var pretendDate: String?
        var isPaused = false
        var speed = 1.0
        var sound = Sound.on
    }

    /// What the fast-forward button goes through, some of the steps of - and +.
    static let speeds: [Double] = [1, 2, 5, 10]

    var onAction: ((Action) -> Void)?
    /// Called each time the menu opens, so the marks in it are current.
    var makeMenu: (() -> NSMenu)?

    private let bar = ControlBar.backdrop(cornerRadius: 22)
    private let dayPill = ControlBar.backdrop(cornerRadius: 13)
    private let dayLabel = NSTextField(labelWithString: "")
    private let previousDayButton = BarButton("backward.end.fill", "Go back a day", key: "Shift-D")
    private let pauseButton = BarButton("pause.fill", "Pause", key: "Space")
    private let speedButton = BarButton("forward.fill", "Fast forward", key: "+")
    private let nextDayButton = BarButton("forward.end.fill", "Skip to next day", key: "D")
    private let soundButton = BarButton("speaker.wave.2.fill", "Turn sound off", key: "S")
    private let menuButton = BarButton("ellipsis.circle", "More")

    private var hideTimer: Timer?
    private var isLeaving = false
    private var isMenuOpen = false
    private var assistance: [NSKeyValueObservation] = []

    init() {
        super.init(frame: .zero)
        appearance = NSAppearance(named: .vibrantDark)
        wantsLayer = true
        alphaValue = 0
        isHidden = true

        for (button, action) in [
            (previousDayButton, Action.previousDay), (pauseButton, .pause), (speedButton, .speed),
            (nextDayButton, .nextDay), (soundButton, .sound),
        ] {
            button.onPress = { [weak self] in self?.onAction?(action) }
        }
        menuButton.onPress = { [weak self] in self?.openMenu() }

        let stack = NSStackView(views: [
            previousDayButton, pauseButton, speedButton, nextDayButton, soundButton, menuButton,
        ])
        stack.spacing = 2
        dayLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        dayLabel.textColor = .white
        dayLabel.alignment = .center

        for view in [stack, dayLabel, bar, dayPill] { view.translatesAutoresizingMaskIntoConstraints = false }
        bar.addSubview(stack)
        dayPill.addSubview(dayLabel)
        addSubview(bar)
        addSubview(dayPill)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: bar.topAnchor, constant: 3),
            stack.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -3),
            stack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -10),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.centerXAnchor.constraint(equalTo: centerXAnchor),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            dayLabel.topAnchor.constraint(equalTo: dayPill.topAnchor, constant: 5),
            dayLabel.bottomAnchor.constraint(equalTo: dayPill.bottomAnchor, constant: -5),
            dayLabel.leadingAnchor.constraint(equalTo: dayPill.leadingAnchor, constant: 12),
            dayLabel.trailingAnchor.constraint(equalTo: dayPill.trailingAnchor, constant: -12),
            dayPill.topAnchor.constraint(equalTo: topAnchor),
            dayPill.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            dayPill.centerXAnchor.constraint(equalTo: centerXAnchor),
            dayPill.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
        ])

        let workspace = NSWorkspace.shared
        assistance = [
            workspace.observe(\.isVoiceOverEnabled) { [weak self] _, _ in self?.assistanceChanged() },
            workspace.observe(\.isSwitchControlEnabled) { [weak self] _, _ in self?.assistanceChanged() },
        ]
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { hideTimer?.invalidate() }

    private static func backdrop(cornerRadius: CGFloat) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        return view
    }

    func update(_ state: State) {
        previousDayButton.isHidden = !state.hasStory
        nextDayButton.isHidden = !state.hasStory

        let day = (state.hasStory ? state.day : nil).map { "Day \($0) of \(StoryKeeper.dayCount)" }
        let text = [day, state.pretendDate].compactMap { $0 }.joined(separator: " · ")
        dayLabel.stringValue = text
        dayPill.isHidden = text.isEmpty

        pauseButton.show(state.isPaused ? "play.fill" : "pause.fill", state.isPaused ? "Play" : "Pause")
        let speed = state.speed == state.speed.rounded() ? "\(Int(state.speed))×" : "\(state.speed)×"
        speedButton.caption = state.speed == 1 ? nil : speed
        speedButton.setAccessibilityValue(state.speed == 1 ? "Normal speed" : speed)
        switch state.sound {
        case .missing: soundButton.show("speaker.slash.fill", "Add sound")
        case .off: soundButton.show("speaker.slash.fill", "Turn sound on")
        case .on: soundButton.show("speaker.wave.2.fill", "Turn sound off")
        }
    }

    /// A click beside a button is no click on the picture.
    override func mouseDown(with event: NSEvent) {}

    // MARK: - Coming and going

    func appear() {
        if isLeaving || isHidden {
            isLeaving = false
            isHidden = false
            animator().alphaValue = 1
        }
        waitToDisappear()
    }

    private func waitToDisappear() {
        hideTimer?.invalidate()
        // Common modes: also while a menu or an alert is open.
        let timer = Timer(timeInterval: 4, repeats: false) { [weak self] _ in self?.disappear() }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    /// Unless somebody still needs it. `atOnce` when something else takes its
    /// place.
    func disappear(atOnce: Bool = false) {
        guard !isHidden else { return }
        if atOnce {
            hideTimer?.invalidate()
            isLeaving = false
            alphaValue = 0
            isHidden = true
            return
        }
        // VoiceOver and Switch Control don't move the mouse.
        guard !Self.staysForAssistance else { return }
        guard !isMenuOpen, !isUnderMouse else { return waitToDisappear() }
        hideTimer?.invalidate()
        isLeaving = true
        // Nothing should lie over the picture on a full screen.
        if window?.styleMask.contains(.fullScreen) == true, window?.isKeyWindow == true {
            NSCursor.setHiddenUntilMouseMoves(true)
        }
        NSAnimationContext.runAnimationGroup { _ in
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            // Unless the mouse has moved in the meantime.
            guard let self, self.isLeaving else { return }
            self.isLeaving = false
            self.isHidden = true
        }
    }

    private var isUnderMouse: Bool {
        guard let window, window.isKeyWindow else { return false }
        return bar.bounds.contains(bar.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    static var staysForAssistance: Bool {
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled
    }

    /// Called when one of them is turned on or off.
    var onAssistanceChange: (() -> Void)?
    private func assistanceChanged() {
        DispatchQueue.main.async { [weak self] in self?.onAssistanceChange?() }
    }

    // MARK: - Menu

    private func openMenu() {
        guard let menu = makeMenu?() else { return }
        isMenuOpen = true
        // Above the button: below it the window ends.
        let top = menuButton.isFlipped ? -menu.size.height - 8 : menuButton.bounds.height + menu.size.height + 8
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: top), in: menuButton)
        isMenuOpen = false
        if !isHidden { waitToDisappear() }
    }
}

/// A white symbol that lights up under the mouse.
private final class BarButton: NSButton {
    var onPress: (() -> Void)?
    private let key: String?
    private var shown: (symbol: String, label: String)?

    init(_ symbol: String, _ label: String, key: String? = nil) {
        self.key = key
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        imageHugsTitle = true
        contentTintColor = .white
        // The keys belong to the show: Space must not press the last button.
        refusesFirstResponder = true
        wantsLayer = true
        layer?.cornerRadius = 8
        target = self
        action = #selector(press)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 44), heightAnchor.constraint(equalToConstant: 38),
        ])
        show(symbol, label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ symbol: String, _ label: String) {
        guard shown?.symbol != symbol || shown?.label != label else { return }
        shown = (symbol, label)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 17, weight: .medium))
        setAccessibilityLabel(label)
        toolTip = key.map { "\(label) (\($0))" } ?? label
    }

    /// A few letters under the symbol; both turn yellow.
    var caption: String? {
        didSet {
            guard caption != oldValue else { return }
            imagePosition = caption == nil ? .imageOnly : .imageAbove
            contentTintColor = caption == nil ? .white : .systemYellow
            attributedTitle = NSAttributedString(string: caption ?? "", attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.systemYellow,
            ])
        }
    }

    @objc private func press() { onPress?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
    }

    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }

    override func viewDidHide() {
        super.viewDidHide()
        layer?.backgroundColor = nil
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    /// `key` is a key without ⌘, which also works while the menu is closed.
    init(_ title: String, symbol: String? = nil, key: String = "", isOn: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(choose), keyEquivalent: key)
        keyEquivalentModifierMask = []
        target = self
        state = isOn ? .on : .off
        image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func choose() { run() }
}

/// The dates to choose from without a calendar.
enum PretendDate: CaseIterable {
    case halloween, stPatrick, christmas, newYear, night

    var title: String {
        switch self {
        case .halloween: return "Halloween"
        case .stPatrick: return "St. Patrick's Day"
        case .christmas: return "Christmas"
        case .newYear: return "New Year's Eve"
        case .night: return "Night"
        }
    }

    /// Which day that is.
    var detail: String {
        switch self {
        case .halloween: return "Oct 31"
        case .stPatrick: return "Mar 17"
        case .christmas: return "Dec 24"
        case .newYear: return "Dec 31"
        case .night: return "today 11:30 pm"
        }
    }

    var date: Date? {
        let calendar = Calendar(identifier: .gregorian)
        func noon(_ month: Int, _ day: Int) -> Date? {
            let year = calendar.component(.year, from: Date())
            return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        }
        switch self {
        case .halloween: return noon(10, 31)
        case .stPatrick: return noon(3, 17)
        case .christmas: return noon(12, 24)
        case .newYear: return noon(12, 31)
        case .night: return calendar.date(bySettingHour: 23, minute: 30, second: 0, of: Date())
        }
    }
}
