//
//  Johnny Castaway for iOS/iPadOS — adding the original files, and changing them later.
//  A sheet over the player.
//

import UIKit
import UniformTypeIdentifiers
import JohnnyKit

final class ImportViewController: UIViewController, UIDocumentPickerDelegate {
    private let importer: AssetImporter
    private let isWelcome: Bool
    private let isForSound: Bool
    private let notice: String?
    private let onImported: (InstalledAssets) -> Void
    private let onRemoved: () -> Void

    private let status = UILabel()
    private var fileRows: [String: UILabel] = [:]
    private var chooseButton: UIButton!
    private var removeButton: UIButton!
    /// Where the last file came from; the other one is most likely there too.
    private var lastFolder: URL?
    private let icon = UIImageView(image: UIImage(named: "WelcomeIcon"))
    private let rows = UIStackView()
    private let stack = UIStackView()
    /// Under the big button: help, and removing the files.
    private let links = UIStackView()
    private var iconSize: NSLayoutConstraint!

    /// `notice` explains why the files are asked for again.
    init(importer: AssetImporter, isWelcome: Bool, isForSound: Bool = false, notice: String? = nil,
         onImported: @escaping (InstalledAssets) -> Void, onRemoved: @escaping () -> Void) {
        self.importer = importer
        self.isWelcome = isWelcome
        self.isForSound = isForSound
        self.notice = notice
        self.onImported = onImported
        self.onRemoved = onRemoved
        super.init(nibName: nil, bundle: nil)
        overrideUserInterfaceStyle = .dark
        title = "Game Files"
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
                self?.importer.discardPending()
                self?.dismiss(animated: true)
            })
        buildUI()
        updateRows()
        if let notice { setStatus(notice, isError: true) }
        fitHeight()
        registerForTraitChanges([UITraitVerticalSizeClass.self, UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in self.fitHeight() }
    }

    // MARK: - Layout

    /// Tightens the page on a phone in landscape, so the buttons show
    /// without scrolling.
    private func fitHeight() {
        let short = traitCollection.verticalSizeClass == .compact
        iconSize.constant = short ? 52 : 96
        icon.layer.cornerRadius = iconSize.constant * 0.23
        stack.spacing = short ? 12 : 18
        let sideBySide = short && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        links.axis = sideBySide ? .horizontal : .vertical
    }

    private func label(_ text: String, _ style: UIFont.TextStyle, _ color: UIColor,
                       bold: Bool = false) -> UILabel {
        let label = UILabel()
        label.text = text
        var font = UIFont.preferredFont(forTextStyle: style)
        if bold, let d = font.fontDescriptor.withSymbolicTraits(.traitBold) {
            font = UIFont(descriptor: d, size: 0)
        }
        label.font = font
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    /// For buttons whose text needs two lines when it is large.
    private static let centered = UIConfigurationTextAttributesTransformer { incoming in
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        var outgoing = incoming
        outgoing.paragraphStyle = style
        return outgoing
    }

    private func buildUI() {
        icon.contentMode = .scaleAspectFit
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        iconSize = icon.widthAnchor.constraint(equalToConstant: 96)
        iconSize.isActive = true
        icon.heightAnchor.constraint(equalTo: icon.widthAnchor).isActive = true

        let heading = label(
            isWelcome ? "Bring the castaway" : isForSound ? "Add sound" : "Change the game files",
            .title1, .white, bold: true)
        heading.accessibilityTraits.insert(.header)
        let body = label(
            isWelcome
                ? "He comes from the original 1992 screensaver. Choose its installer, "
                    + "johnnycastaway.exe, which has everything. Or choose the folder or zip "
                    + "with RESOURCE.MAP, RESOURCE.001 and, for sound, SCRANTIC.SCR."
                : isForSound
                ? "The sounds are in the original screensaver. Choose its installer, "
                    + "johnnycastaway.exe, or its program, SCRANTIC.SCR. "
                    + "Separate sound files, sound0.wav to sound24.wav, work too."
                : "Choose the original installer, a new RESOURCE.MAP and RESOURCE.001, or the sounds.",
            .body, .secondaryLabel)
        // Any larger, and the file names in it break across lines.
        body.maximumContentSizeCategory = .accessibilityMedium

        for name in AssetImporter.requiredFiles {
            let row = label("", .body, .white)
            row.textAlignment = .natural
            // A file name can't wrap, and larger than this it is cut off.
            row.maximumContentSizeCategory = .accessibilityMedium
            fileRows[name] = row
            rows.addArrangedSubview(row)
        }
        rows.axis = .vertical
        rows.spacing = 10
        rows.isLayoutMarginsRelativeArrangement = true
        rows.directionalLayoutMargins = .init(top: 14, leading: 18, bottom: 14, trailing: 18)
        rows.backgroundColor = UIColor(white: 0.13, alpha: 1)
        rows.layer.cornerRadius = 14
        rows.layer.cornerCurve = .continuous

        var choose = UIButton.Configuration.filled()
        choose.title = Self.chooseTitle
        choose.buttonSize = .large
        choose.titleTextAttributesTransformer = Self.centered
        choose.cornerStyle = .large
        choose.imagePadding = 8
        chooseButton = UIButton(configuration: choose, primaryAction: UIAction { [weak self] _ in
            self?.pick()
        })
        chooseButton.accessibilityIdentifier = "choose"

        var help = UIButton.Configuration.plain()
        help.title = "How do I get the files?"
        help.titleTextAttributesTransformer = Self.centered
        let helpButton = UIButton(configuration: help, primaryAction: UIAction { [weak self] _ in
            let nav = UINavigationController(rootViewController: HelpViewController())
            nav.modalPresentationStyle = .formSheet
            nav.overrideUserInterfaceStyle = .dark
            self?.present(nav, animated: true)
        })

        var remove = UIButton.Configuration.plain()
        remove.title = "Remove the Game Files"
        remove.titleTextAttributesTransformer = Self.centered
        remove.baseForegroundColor = .systemRed
        removeButton = UIButton(configuration: remove, primaryAction: UIAction { [weak self] _ in
            self?.confirmRemoval()
        })
        removeButton.accessibilityIdentifier = "remove"
        removeButton.isHidden = isForSound || !importer.isInstalled

        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .callout)
        status.adjustsFontForContentSizeCategory = true
        status.textAlignment = .center
        status.isHidden = true
        status.accessibilityIdentifier = "status"

        links.addArrangedSubview(helpButton)
        links.addArrangedSubview(removeButton)
        links.alignment = .center
        links.spacing = 8
        for v in [icon, heading, body, rows, status, chooseButton!, links] {
            stack.addArrangedSubview(v)
        }
        stack.axis = .vertical
        stack.alignment = .center
        stack.setCustomSpacing(8, after: heading)
        stack.setCustomSpacing(8, after: chooseButton)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Scrolls when it doesn't fit: phones in landscape, large text.
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let content = UIView()
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        content.addSubview(stack)

        let fill = stack.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -48)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            stack.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor, constant: -48),
            fill,
            rows.widthAnchor.constraint(equalTo: stack.widthAnchor),
            chooseButton.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    /// Shows which file is still to come, once only one has been chosen.
    private func updateRows() {
        let have = Set(importer.pendingFiles)
        rows.isHidden = have.isEmpty
        for (name, row) in fileRows {
            let done = have.contains(name)
            let symbol = NSTextAttachment()
            symbol.image = UIImage(
                systemName: done ? "checkmark.circle.fill" : "circle",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .body))?
                .withTintColor(done ? .systemGreen : .secondaryLabel)
            let text = NSMutableAttributedString(attachment: symbol)
            text.append(NSAttributedString(string: "  \(name)"))
            row.attributedText = text
            row.accessibilityLabel = "\(name), \(done ? "added" : "needed")"
        }
    }

    private func setStatus(_ text: String?, isError: Bool = false) {
        status.text = text
        status.textColor = isError ? .systemOrange : .white
        status.isHidden = text == nil
        if let text { UIAccessibility.post(notification: .announcement, argument: text) }
    }

    private func setBusy(_ busy: Bool) {
        chooseButton.isEnabled = !busy
        removeButton.isEnabled = !busy
        // Cancelling half-way would still swap the files a moment later.
        navigationItem.leftBarButtonItem?.isEnabled = !busy
        chooseButton.configuration?.showsActivityIndicator = busy
        chooseButton.configuration?.title = busy ? "Importing…" : Self.chooseTitle
    }

    // MARK: - Removal

    private func confirmRemoval() {
        let alert = UIAlertController(
            title: "Remove the game files?",
            message: "This deletes the copies in this app, and the castaway leaves the island. "
                + "The files you imported them from are not touched. "
                + "If you add them again, the story goes on where it was.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { [weak self] _ in
            self?.remove()
        })
        present(alert, animated: true)
    }

    private func remove() {
        do {
            try importer.removeInstall()
            onRemoved()
        } catch {
            setStatus("The game files couldn't be removed. \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Import

    private static let chooseTitle = "Choose Files"

    private static let noSoundsMessage = "There are no sounds in what you chose."

    private static func hasSounds(_ assets: InstalledAssets) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: assets.directory.path)) ?? []
        return names.contains { $0.hasPrefix("sound") }
    }

    private func pick() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder, .data])
        picker.allowsMultipleSelection = true
        // On iOS 18 the picker shows that folder and then goes up a level, with
        // or without this. From iOS 26 on it stays.
        picker.directoryURL = lastFolder
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        lastFolder = urls.first?.deletingLastPathComponent()
        setBusy(true)
        setStatus(nil)
        let importer = self.importer
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try importer.add(urls) }
            }.value
            guard let self else { return }
            self.setBusy(false)
            self.updateRows()
            switch result {
            case .success(.installed(let assets)) where self.isForSound && !Self.hasSounds(assets):
                self.setStatus(Self.noSoundsMessage, isError: true)
            case .success(.installed(let assets)):
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.onImported(assets)
            case .success(.needs(let missing)):
                self.setStatus("Now choose \(missing.joined(separator: " and ")).")
            case .failure(ImportError.nothingFound) where self.isForSound:
                self.setStatus(Self.noSoundsMessage, isError: true)
            case .failure(let error):
                self.setStatus(error.localizedDescription, isError: true)
            }
        }
    }
}
