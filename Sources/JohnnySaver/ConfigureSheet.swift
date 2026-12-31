//
//  Johnny Castaway for macOS — options sheet (programmatic, no XIB).
//
//  Lets the user import RESOURCE.MAP/RESOURCE.001 (NSOpenPanel works in
//  the legacyScreenSaver sandbox via the powerbox), toggle sound, and
//  reset the story.
//

import AppKit
import CastawayEngine
import JohnnyKit
import ScreenSaver

struct SaverSettings {
    static let moduleName = "net.cyduck.JohnnyCastaway"

    /// One object for reading and writing: ScreenSaverDefaults keeps a new
    /// value to itself until synchronize() is called on that same object.
    let defaults: UserDefaults?

    init(moduleName: String = Self.moduleName) {
        defaults = ScreenSaverDefaults(forModuleWithName: moduleName)
    }

    var soundEnabled: Bool {
        get { defaults?.object(forKey: "soundEnabled") == nil ? true : defaults!.bool(forKey: "soundEnabled") }
        nonmutating set {
            defaults?.set(newValue, forKey: "soundEnabled")
            defaults?.synchronize()
        }
    }

    var look: PictureLook {
        get { defaults.map(PictureLook.saved) ?? .original }
        nonmutating set {
            guard let defaults else { return }
            newValue.save(in: defaults)
            defaults.synchronize()
        }
    }

    func resetStory() {
        guard let defaults else { return }
        StoryKeeper(defaults: defaults).restart()
    }
}

final class ConfigureSheet: NSObject {

    let window: NSWindow
    /// Called after new game files are in place.
    var onImport: (() -> Void)?
    var onLookChange: (() -> Void)?
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let importButton = NSButton(title: "Import Game Files…", target: nil, action: nil)
    private let soundCheckbox = NSButton(
        checkboxWithTitle: "Play sounds", target: nil, action: nil)
    private let lookMenu = NSPopUpButton()
    private var settings = SaverSettings()

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 240),
            styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Johnny Castaway Options"
        buildUI()
        refresh()
    }

    /// Shows how things are now. The sheet is kept between openings.
    func refresh() {
        settings = SaverSettings()
        soundCheckbox.state = settings.soundEnabled ? .on : .off
        lookMenu.selectItem(at: PictureLook.available.firstIndex(of: settings.look) ?? 0)
        refreshStatus()
    }

    private func buildUI() {
        let title = NSTextField(labelWithString: "Johnny Castaway")
        title.font = .boldSystemFont(ofSize: 16)

        soundCheckbox.target = self
        soundCheckbox.action = #selector(toggleSound(_:))
        for look in PictureLook.available {
            lookMenu.addItem(withTitle: look.title)
            lookMenu.lastItem?.toolTip = look.summary
        }
        lookMenu.target = self
        lookMenu.action = #selector(chooseLook(_:))
        let lookRow = NSStackView(views: [NSTextField(labelWithString: "Look:"), lookMenu])
        lookMenu.setAccessibilityLabel("Look")
        importButton.target = self
        importButton.action = #selector(importAssets(_:))
        let resetButton = NSButton(
            title: "Reset Story to Day 1", target: self, action: #selector(resetStory(_:)))
        let doneButton = NSButton(title: "Done", target: self, action: #selector(close(_:)))
        doneButton.keyEquivalent = "\r"

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.isSelectable = false
        statusLabel.preferredMaxLayoutWidth = 380

        let stack = NSStackView(views: [
            title, statusLabel, importButton, soundCheckbox, lookRow, resetButton, doneButton,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView(frame: window.frame)
        window.contentView = content
        content.addSubview(stack)
        // Held at the bottom too, so the window grows with a long message.
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 420),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    private func show(_ message: String, isError: Bool = false) {
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
        statusLabel.stringValue = message
    }

    private func refreshStatus() {
        guard let folder = AssetLocator.find() else {
            show("Johnny isn't on the island yet. He comes with the original screensaver: choose "
                + "its installer, johnnycastaway.exe, or the folder with its files.")
            return
        }
        if (try? GameFiles(folder: folder)) != nil {
            show("The game files are here. Johnny is ready.")
        } else {
            show(ImportError.damagedInstallMessage, isError: true)
        }
    }

    @objc private func toggleSound(_ sender: NSButton) {
        settings.soundEnabled = sender.state == .on
    }

    @objc private func chooseLook(_ sender: NSPopUpButton) {
        settings.look = PictureLook.available[max(0, sender.indexOfSelectedItem)]
        onLookChange?()
    }

    @objc private func importAssets(_ sender: NSButton) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose johnnycastaway.exe, or the folder or zip with RESOURCE.MAP and RESOURCE.001"
        panel.prompt = "Import"

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            let urls = panel.urls
            self.importButton.isEnabled = false
            self.show("Importing…")
            // Off the main thread: files in iCloud have to download first.
            DispatchQueue.global(qos: .userInitiated).async {
                // The files are checked before anything is replaced.
                let result = Result { try AssetLocator.importAssets(picked: urls) }
                DispatchQueue.main.async { self.finishImport(result) }
            }
        }
    }

    private func finishImport(_ result: Result<Bool, Error>) {
        importButton.isEnabled = true
        switch result {
        case .success:
            show("Imported. Johnny is ready.")
            onImport?()
        case .failure(let error):
            let kept = AssetLocator.find() != nil ? " The files you had are still in place." : ""
            show(ImportError.message(for: error) + kept, isError: true)
        }
    }

    @objc private func resetStory(_ sender: NSButton) {
        settings.resetStory()
        show("Story reset. Johnny starts over on day 1.")
    }

    @objc private func close(_ sender: NSButton) {
        if let parent = window.sheetParent { parent.endSheet(window) } else { window.close() }
    }
}
