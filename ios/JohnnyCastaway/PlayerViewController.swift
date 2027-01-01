//
//  Johnny Castaway for iOS/iPadOS — full-screen player.
//  Letterboxed 640x480 in any orientation or window size, except where it
//  nearly fits and fills the screen (PictureFit). The screen stays awake
//  while Johnny plays; the show pauses when the app leaves the foreground.
//  A tap shows the controls. Until there are game files it plays the empty
//  island, with a button to add them.
//

import UIKit
import JohnnyKit
#if DEBUG
import CastawayEngine
#endif

final class PlayerViewController: UIViewController {
    private let importer: AssetImporter
    private var assets: InstalledAssets
    private let johnny = JohnnyView()
    /// Why the files are asked for again, to say once.
    private var notice: String?
    /// Called with the game files that take the place of the sample.
    private let onArrival: ((InstalledAssets) -> Void)?
    /// Where the castaway is seen to arrive before the show begins, if at all.
    private let arrivalIsland: InstalledAssets?
    /// Called when the game files have been removed.
    private let onRemoval: () -> Void

    /// Only on the empty island: what's missing, and the way to add it.
    private let invitation = UIStackView()
    private let invitationText = UILabel()
    private var invitationIsNew = true
    private let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let hint = UILabel()
    /// Above the bar, so that changing the day shows at once.
    private let dayLabel = UILabel()
    private let dayPill = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private var previousDayButton: UIButton!
    private var nextDayButton: UIButton!
    private var pauseButton: UIButton!
    private var speedButton: UIButton!
    private var soundButton: UIButton!
    private let menuButton = MenuButton(type: .system)
    private var hideTimer: Timer?
    /// Changes at once, while the bar takes a moment to fade: a tap in that
    /// moment has to bring it back.
    private var controlsShown = false

    private var userPaused = false
    private var isActive = true
    /// Nil for a date from the calendar.
    private var preview: Preview? = Preview.none

    /// What the fast-forward button goes through, some of the Mac's steps.
    private static let speeds: [Double] = [1, 2, 5, 10]

    /// Pretend dates, like the T key on the Mac.
    private enum Preview: CaseIterable {
        case none, night, halloween, stPatrick, christmas, newYear

        var title: String {
            switch self {
            case .none: return "Today"
            case .night: return "Night"
            case .halloween: return "Halloween"
            case .stPatrick: return "St. Patrick's Day"
            case .christmas: return "Christmas"
            case .newYear: return "New Year's Eve"
            }
        }

        var offset: TimeInterval? {
            let calendar = Calendar(identifier: .gregorian)
            let year = calendar.component(.year, from: Date())
            func at(_ month: Int, _ day: Int) -> Date? {
                calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
            }
            let date: Date?
            switch self {
            case .none: date = nil
            case .night: date = calendar.date(bySettingHour: 23, minute: 30, second: 0, of: Date())
            case .halloween: date = at(10, 31)
            case .stPatrick: date = at(3, 17)
            case .christmas: date = at(12, 24)
            case .newYear: date = at(12, 31)
            }
            return date?.timeIntervalSinceNow
        }
    }

    init(assets: InstalledAssets, importer: AssetImporter, notice: String? = nil, arrivalIsland: InstalledAssets? = nil,
         onArrival: ((InstalledAssets) -> Void)? = nil, onRemoval: @escaping () -> Void) {
        self.assets = assets
        self.importer = importer
        self.notice = notice
        self.arrivalIsland = arrivalIsland
        self.onArrival = onArrival
        self.onRemoval = onRemoval
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func loadView() { view = johnny }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        johnny.isMuted = UserDefaults.standard.bool(forKey: "soundOff")
        johnny.look = PictureLook.saved(in: .standard)

        buildControls()
        if assets.isSample { buildInvitation() }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        view.addGestureRecognizer(tap)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(resign),
                       name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(becomeActive),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
        for name in [UIAccessibility.voiceOverStatusDidChangeNotification,
                     UIAccessibility.switchControlStatusDidChangeNotification] {
            nc.addObserver(self, selector: #selector(assistanceChanged), name: name, object: nil)
        }

        isActive = UIApplication.shared.applicationState != .background
        #if DEBUG
        // Simulator pictures: JC_DATE=6-15-23 is June 15 at 11 PM.
        let parts = (ProcessInfo.processInfo.environment["JC_DATE"] ?? "").split(separator: "-").compactMap { Int($0) }
        if parts.count == 3 {
            let calendar = Calendar(identifier: .gregorian)
            let year = calendar.component(.year, from: Date())
            let date = calendar.date(from: DateComponents(year: year, month: parts[0], day: parts[1], hour: parts[2]))
            johnny.dateOffset = date?.timeIntervalSinceNow
        }
        #endif
        if let arrivalIsland {
            johnny.onArrivalEnd = { [weak self] in
                self?.refresh()
                self?.showControlsHint()
            }
            johnny.startArrival(on: arrivalIsland, then: assets)
        } else {
            johnny.start(assets)
        }
        #if DEBUG
        if let text = ProcessInfo.processInfo.environment["JC_STILL"], let still = StillView(text, files: assets.files) {
            invitationIsNew = false
            UserDefaults.standard.set(true, forKey: "controlsHintSeen")
            johnny.stop()
            still.frame = view.bounds
            still.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(still, at: 0)
        }
        #endif
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if notice != nil { changeFiles() }
        if assets.isSample {
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                self?.invitationIsNew = false
                self?.updateInvitation(controls: self?.controlsShown == true)
            }
        }
        if Self.controlsStay { setControls(visible: true) }
        if johnny.isArriving {
            showHint("Tap to skip", for: 8)
        } else {
            showControlsHint()
        }
        #if DEBUG
        // Simulator screenshots: simctl has no way to rotate.
        if ProcessInfo.processInfo.arguments.contains("-jcLandscape"), let scene = view.window?.windowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        #endif
    }

    deinit {
        hideTimer?.invalidate()
        johnny.stop()
    }

    private func showControlsHint() {
        guard !Self.controlsStay, !UserDefaults.standard.bool(forKey: "controlsHintSeen") else { return }
        // Not in front of Johnny for good; it returns next time.
        showHint("Tap for controls", for: 15)
    }

    private func showHint(_ text: String, for seconds: Double) {
        hint.text = text
        UIView.animate(withDuration: 0.4, delay: 1) { self.hint.alpha = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            // Another one may have taken its place.
            guard let self, self.hint.text == text else { return }
            UIView.animate(withDuration: 0.4) { self.hint.alpha = 0 }
        }
    }

    // MARK: - Playing state

    private func refresh() {
        johnny.isPaused = userPaused || !isActive
        UIApplication.shared.isIdleTimerDisabled = isActive && !userPaused

        pauseButton.configuration?.image = UIImage(systemName: userPaused ? "play.fill" : "pause.fill")
        pauseButton.accessibilityLabel = userPaused ? "Play" : "Pause"

        dayLabel.text = "Day \(johnny.storyDay) of \(StoryKeeper.dayCount)"
            + (johnny.dateOffset == nil ? "" : " · \(pretendDateText)")

        let isFast = johnny.speed != 1
        let speed = "\(Int(johnny.speed))×"
        speedButton.configuration?.attributedTitle = isFast
            ? AttributedString(speed, attributes: .init([.font: UIFont.systemFont(ofSize: 12, weight: .semibold)]))
            : nil
        speedButton.configuration?.baseForegroundColor = isFast ? .systemYellow : .white
        speedButton.accessibilityValue = isFast ? speed : "Normal speed"

        let isSilent = johnny.isMuted || !johnny.hasSounds
        soundButton.configuration?.image = UIImage(systemName: isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
        soundButton.accessibilityLabel = !johnny.hasSounds ? "Add sound"
            : johnny.isMuted ? "Turn sound on" : "Turn sound off"
    }

    @objc private func resign() { isActive = false; refresh() }
    @objc private func becomeActive() { isActive = true; refresh() }
    @objc private func assistanceChanged() { setControls(visible: Self.controlsStay) }

    // MARK: - Controls

    private func buildControls() {
        func setUp(_ b: UIButton, _ symbol: String, _ label: String) {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: symbol)
            config.preferredSymbolConfigurationForImage = .init(pointSize: 20, weight: .medium)
            config.baseForegroundColor = .white
            b.configuration = config
            b.accessibilityLabel = label
            // Narrower when the window is: six of these don't fit everywhere.
            let width = b.widthAnchor.constraint(equalToConstant: 60)
            width.priority = .defaultHigh
            width.isActive = true
            b.heightAnchor.constraint(equalToConstant: 52).isActive = true
        }
        pauseButton = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            self.userPaused.toggle()
            self.refresh()
            self.scheduleHide()
        })
        setUp(pauseButton, "pause.fill", "Pause")
        previousDayButton = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            self?.replay { $0.goBackADay() }
        })
        setUp(previousDayButton, "backward.end.fill", "Go back a day")
        nextDayButton = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            self?.replay { $0.skipToNextDay() }
        })
        setUp(nextDayButton, "forward.end.fill", "Skip to next day")
        speedButton = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let next = Self.speeds.firstIndex(of: self.johnny.speed).map { $0 + 1 } ?? 0
            self.johnny.speed = Self.speeds[next % Self.speeds.count]
            // Asking for more speed also ends a pause.
            self.userPaused = false
            self.refresh()
            self.scheduleHide()
        })
        setUp(speedButton, "forward.fill", "Fast forward")
        speedButton.configuration?.imagePlacement = .top
        speedButton.configuration?.imagePadding = 1
        speedButton.configuration?.contentInsets = .zero
        soundButton = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            guard self.johnny.hasSounds else { return self.changeFiles(forSound: true) }
            self.johnny.isMuted.toggle()
            UserDefaults.standard.set(self.johnny.isMuted, forKey: "soundOff")
            self.refresh()
            self.scheduleHide()
        })
        setUp(soundButton, "speaker.wave.2.fill", "Turn sound off")
        setUp(menuButton, "ellipsis.circle", "More")
        // Don't let the bar vanish from under an open menu, nor stay for
        // good when the menu is closed without a choice.
        menuButton.onOpen = { [weak self] in self?.hideTimer?.invalidate() }
        menuButton.onClose = { [weak self] in
            if self?.controlsShown == true { self?.scheduleHide() }
        }
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.preferredMenuElementOrder = .fixed
        menuButton.makeMenu = { [weak self] in UIMenu(children: self?.menuItems() ?? []) }
        menuButton.menu = UIMenu()

        // The empty island has no story to go through.
        let stack = UIStackView(arrangedSubviews: assets.isSample
            ? [pauseButton, speedButton, soundButton, menuButton]
            : [previousDayButton, pauseButton, speedButton, nextDayButton, soundButton, menuButton])
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.contentView.addSubview(stack)
        bar.layer.cornerRadius = 26
        bar.layer.cornerCurve = .continuous
        bar.clipsToBounds = true
        bar.alpha = 0
        bar.isHidden = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bar)

        hint.font = .preferredFont(forTextStyle: .callout)
        hint.adjustsFontForContentSizeCategory = true
        hint.textColor = .white
        hint.textAlignment = .center
        hint.numberOfLines = 0
        hint.shadowColor = .black
        hint.shadowOffset = CGSize(width: 0, height: 1)
        hint.alpha = 0
        hint.isAccessibilityElement = false
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)

        dayLabel.font = .preferredFont(forTextStyle: .callout)
        dayLabel.adjustsFontForContentSizeCategory = true
        dayLabel.textColor = .white
        dayLabel.textAlignment = .center
        dayLabel.numberOfLines = 0
        dayLabel.translatesAutoresizingMaskIntoConstraints = false
        dayPill.contentView.addSubview(dayLabel)
        dayPill.layer.cornerRadius = 14
        dayPill.layer.cornerCurve = .continuous
        dayPill.clipsToBounds = true
        dayPill.alpha = 0
        dayPill.isHidden = true
        dayPill.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dayPill)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: bar.contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: bar.contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor, constant: -8),
            bar.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 8),
            dayLabel.topAnchor.constraint(equalTo: dayPill.contentView.topAnchor, constant: 4),
            dayLabel.bottomAnchor.constraint(equalTo: dayPill.contentView.bottomAnchor, constant: -4),
            dayLabel.leadingAnchor.constraint(equalTo: dayPill.contentView.leadingAnchor, constant: 12),
            dayLabel.trailingAnchor.constraint(equalTo: dayPill.contentView.trailingAnchor, constant: -12),
            dayPill.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
            dayPill.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            dayPill.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 8),
            bar.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            hint.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            hint.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 16),
            hint.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -24),
        ])
    }

    private func buildInvitation() {
        invitationText.text = "Only a crab lives here so far. The castaway comes with the original 1992 screensaver."
        invitationText.font = .preferredFont(forTextStyle: .callout)
        invitationText.adjustsFontForContentSizeCategory = true
        invitationText.maximumContentSizeCategory = .accessibilityMedium
        invitationText.textColor = .white
        invitationText.textAlignment = .center
        invitationText.numberOfLines = 0

        var config = UIButton.Configuration.filled()
        config.title = "Add the Original Files"
        config.image = UIImage(systemName: "folder.badge.plus")
        config.imagePadding = 8
        config.cornerStyle = .capsule
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.changeFiles() })
        button.maximumContentSizeCategory = .accessibilityMedium
        button.accessibilityIdentifier = "add-files"

        invitation.addArrangedSubview(invitationText)
        invitation.addArrangedSubview(button)
        invitation.axis = .vertical
        invitation.alignment = .center
        invitation.spacing = 10
        invitation.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(invitation)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            invitation.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            invitation.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            invitation.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 24),
            invitation.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])
    }

    /// The text goes above the picture. Where there is no room, the button is
    /// enough.
    /// Before the layout, not after it: a stack that loses its text afterwards
    /// leaves the button off the middle.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard assets.isSample else { return }
        let picture = min(view.bounds.height, view.bounds.width * 3 / 4)
        let room = (view.bounds.height - picture) / 2 - view.safeAreaInsets.top
        let hides = room < 130
        if invitationText.isHidden != hides {
            invitationText.isHidden = hides
            updateInvitation(controls: controlsShown)
        }
    }

    /// On top of the picture, the button comes and goes with the controls once
    /// it has been there for a while.
    private func updateInvitation(controls: Bool) {
        let shows = !invitationText.isHidden || invitationIsNew || controls
        UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState) {
            self.invitation.alpha = shows ? 1 : 0
        }
    }

    private func menuItems() -> [UIMenuElement] {
        let startOver = UIAction(
            title: "Start Story Over", image: UIImage(systemName: "arrow.counterclockwise")
        ) { [weak self] _ in self?.replay { $0.restartStory() } }
        let dates = UIMenu(
            title: "Pretend It's…", image: UIImage(systemName: "calendar"),
            children: [UIMenu(options: .displayInline, children: Preview.allCases.map { option in
                UIAction(title: option.title, state: option == preview ? .on : .off) { [weak self] _ in
                    self?.preview = option
                    self?.replay { $0.dateOffset = option.offset }
                }
            }), UIAction(
                title: "Choose a Date…", subtitle: preview == nil ? pretendDateText : nil,
                state: preview == nil ? .on : .off
            ) { [weak self] _ in self?.chooseDate() }])
        let looks = UIMenu(
            title: "Look", subtitle: johnny.look.title, image: UIImage(systemName: "paintpalette"),
            children: PictureLook.available.map { look in
                UIAction(title: look.title, subtitle: look.summary, state: look == johnny.look ? .on : .off) { [weak self] _ in
                    self?.johnny.look = look
                    look.save(in: .standard)
                    self?.scheduleHide()
                }
            })
        let files = UIAction(
            title: assets.isSample ? "Add the Original Files…" : "Game Files…", image: UIImage(systemName: "folder")
        ) { [weak self] _ in self?.changeFiles() }
        let about = UIAction(
            title: "About", image: UIImage(systemName: "info.circle")
        ) { [weak self] _ in self?.showAbout() }
        return [
            UIMenu(options: .displayInline, children: assets.isSample ? [dates] : [startOver, dates]),
            UIMenu(options: .displayInline, children: [looks]),
            UIMenu(options: .displayInline, children: [files, about]),
        ]
    }

    /// Runs a change that restarts the scene, which also ends a pause:
    /// otherwise nothing would seem to happen.
    private func replay(_ change: (JohnnyView) -> Void) {
        userPaused = false
        change(johnny)
        refresh()
        scheduleHide()
    }

    @objc private func tapped() {
        if johnny.isArriving { return johnny.endArrival() }
        UserDefaults.standard.set(true, forKey: "controlsHintSeen")
        UIView.animate(withDuration: 0.2) { self.hint.alpha = 0 }
        setControls(visible: !controlsShown)
    }

    /// VoiceOver and Switch Control can't tap the picture to bring the
    /// controls back, so they never hide then.
    private static var controlsStay: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["JC_CONTROLS_STAY"] != nil { return true }
        #endif
        return UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
    }

    private func setControls(visible wanted: Bool) {
        let visible = wanted || Self.controlsStay
        controlsShown = visible
        if visible {
            // The story may have moved on since.
            refresh()
            bar.isHidden = false
            dayPill.isHidden = assets.isSample
        }
        UIView.animate(withDuration: 0.2, delay: 0, options: .beginFromCurrentState) {
            self.bar.alpha = visible ? 1 : 0
            self.dayPill.alpha = visible ? 1 : 0
        } completion: { finished in
            guard finished, self.controlsShown == visible else { return }
            self.bar.isHidden = !visible
            self.dayPill.isHidden = !visible || self.assets.isSample
        }
        updateInvitation(controls: visible)
        if visible { scheduleHide() } else { hideTimer?.invalidate() }
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        guard !userPaused, !Self.controlsStay else { return }
        hideTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            self?.setControls(visible: false)
        }
    }

    // MARK: - Sheets

    /// `forSound` when the files so far have none: the two game files play
    /// silently, and nothing else says why.
    private func changeFiles(forSound: Bool = false) {
        setControls(visible: false)
        let screen = ImportViewController(
            importer: importer, isWelcome: assets.isSample, isForSound: forSound, notice: notice
        ) { [weak self] assets in
            guard let self else { return }
            if let onArrival = self.onArrival {
                self.dismiss(animated: true) { onArrival(assets) }
                return
            }
            self.dismiss(animated: true)
            self.assets = assets
            self.replay { $0.start(assets) }
            self.refresh()
        } onRemoved: { [weak self] in
            guard let self else { return }
            self.dismiss(animated: true) { self.onRemoval() }
        }
        notice = nil
        let nav = UINavigationController(rootViewController: screen)
        nav.overrideUserInterfaceStyle = .dark  // for the title too
        nav.modalPresentationStyle = .formSheet
        nav.isModalInPresentation = true
        present(nav, animated: true)
    }

    private var pretendDate: Date { Date().addingTimeInterval(johnny.dateOffset ?? 0) }

    /// In the Gregorian calendar, like the holidays.
    private var pretendDateText: String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.calendar = Calendar(identifier: .gregorian)
        return pretendDate.formatted(style)
    }

    private func chooseDate() {
        setControls(visible: false)
        let screen = PretendDateViewController(
            date: pretendDate, isPretending: johnny.dateOffset != nil
        ) { [weak self] date in
            self?.preview = date == nil ? Preview.none : nil
            self?.replay { $0.dateOffset = date?.timeIntervalSinceNow }
        }
        let nav = UINavigationController(rootViewController: screen)
        nav.overrideUserInterfaceStyle = .dark  // for the title too
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func showAbout() {
        setControls(visible: false)
        let nav = UINavigationController(rootViewController: AboutViewController())
        nav.overrideUserInterfaceStyle = .dark  // for the title too
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}

/// Reports when its menu opens and closes.
private final class MenuButton: UIButton {
    /// Called each time it opens, so the day and tick marks are current. Not
    /// a deferred element, which fills the menu in after it has opened.
    var makeMenu: (() -> UIMenu)?
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        if let makeMenu { menu = makeMenu() }
        return super.contextMenuInteraction(interaction, configurationForMenuAtLocation: location)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        onOpen?()
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        onClose?()
    }
}

extension PlayerViewController: UIGestureRecognizerDelegate {
    /// Taps on the control bar and on the invitation belong to their buttons.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let touched = touch.view else { return true }
        return !touched.isDescendant(of: bar) && !touched.isDescendant(of: invitation)
    }
}

/// A page, not an alert: those are see-through on iOS 27, and their text is hard
/// to read over the bright sky.
private final class AboutViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        title = "Castaway \(version)"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        for text in [
            "A crab's island, drawn for this app. It also plays your own copy of Screen Antics: Johnny Castaway "
                + "(© 1992 Sierra On-Line / Dynamix, not affiliated).",
            "Made by d4rkwyng. Open source under the MIT license.",
        ] {
            let label = UILabel()
            label.text = text
            label.font = .preferredFont(forTextStyle: .body)
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
            stack.addArrangedSubview(label)
        }
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(24, after: last) }

        func add(_ title: String, _ action: @escaping () -> Void) {
            var config = UIButton.Configuration.tinted()
            config.title = title
            config.titleTextAttributesTransformer = ImportViewController.centered
            config.buttonSize = .large
            stack.addArrangedSubview(UIButton(configuration: config, primaryAction: UIAction { _ in action() }))
        }
        add("Help") { UIApplication.shared.open(HelpViewController.guideURL) }
        add("Privacy Policy") { UIApplication.shared.open(HelpViewController.privacyURL) }
        add("Source Code") {
            UIApplication.shared.open(URL(string: "https://github.com/d4rkwyng/johnny-castaway-mac")!)
        }
        add("License") { [weak self] in
            self?.navigationController?.pushViewController(LicenseViewController(), animated: true)
        }

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
        ])
    }
}

/// The license texts that come with the app.
private final class LicenseViewController: UIViewController {
    override func loadView() {
        let text = UITextView()
        text.isEditable = false
        text.font = .preferredFont(forTextStyle: .footnote)
        text.adjustsFontForContentSizeCategory = true
        text.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 20, right: 16)
        text.text = Bundle.main.url(forResource: "Licenses", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        view = text
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        title = "License"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
    }
}

#if DEBUG
/// One chosen picture of the show, standing still, for the App Store's pictures.
/// JC_STILL="CRAB 8;3;380;6-15-12" is that scene with random numbers from seed
/// 3, after 380 updates, on June 15 at noon. "-" for the scene is the title.
private final class StillView: UIView {
    private lazy var screen = PictureScreen(host: layer)

    init?(_ text: String, files: GameFiles) {
        let parts = text.split(separator: ";").map(String.init)
        guard parts.count == 4, let seed = UInt64(parts[1]), let updates = Int(parts[2]) else { return nil }
        let day = parts[3].split(separator: "-").compactMap { Int($0) }
        let calendar = Calendar(identifier: .gregorian)
        guard day.count == 3, let date = calendar.date(
            from: DateComponents(year: 2027, month: day[0], day: day[1], hour: day[2])) else { return nil }
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .black
        clipsToBounds = true
        var settings = ShowSettings()
        settings.forcedScene = SceneID(parts[0])
        settings.showsIntro = parts[0] == "-"
        let show = Show(files: files, seed: seed, settings: settings, clock: Show.Clock(calendar: calendar) { date })
        for _ in 0..<updates { _ = show.step() }
        screen.look = PictureLook.saved(in: .standard)
        screen.show(show.picture)
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        screen.scale = traitCollection.displayScale
        screen.fills = PictureFit.fills(bounds.size)
        screen.layoutChanged()
    }
}
#endif
