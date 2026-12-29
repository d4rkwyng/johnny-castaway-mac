//
//  Johnny Castaway for macOS — options sheet (programmatic, no XIB).
//
//  Lets the user import RESOURCE.MAP/RESOURCE.001 (NSOpenPanel works in
//  the legacyScreenSaver sandbox via the powerbox), toggle sound, and
//  reset the story.
//
//  GPL-3.0-or-later; see LICENSE.
//

import AppKit
import ScreenSaver
import JohnnyEngine
import JohnnyEngineAppKit

struct SaverSettings {
    static let moduleName = "net.cyduck.JohnnyCastaway"

    private var defaults: UserDefaults? {
        ScreenSaverDefaults(forModuleWithName: Self.moduleName)
    }

    var soundEnabled: Bool {
        get { defaults?.object(forKey: "soundEnabled") == nil ? true : defaults!.bool(forKey: "soundEnabled") }
        nonmutating set {
            defaults?.set(newValue, forKey: "soundEnabled")
            defaults?.synchronize()
        }
    }

    func resetStory() {
        defaults?.removeObject(forKey: "storyCurrentDay")
        defaults?.removeObject(forKey: "storyLastDate")
        defaults?.synchronize()
    }
}

final class ConfigureSheet: NSObject {

    let window: NSWindow
    private let statusLabel = NSTextField(labelWithString: "")
    private let soundCheckbox = NSButton(
        checkboxWithTitle: "Play sounds", target: nil, action: nil)
    private let settings = SaverSettings()

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 240),
            styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.title = "Johnny Castaway Options"
        buildUI()
        refreshStatus()
    }

    private func buildUI() {
        let title = NSTextField(labelWithString: "Johnny Castaway")
        title.font = .boldSystemFont(ofSize: 16)

        soundCheckbox.target = self
        soundCheckbox.action = #selector(toggleSound(_:))
        soundCheckbox.state = settings.soundEnabled ? .on : .off

        let importButton = NSButton(
            title: "Import Game Files…", target: self, action: #selector(importAssets(_:)))
        let resetButton = NSButton(
            title: "Reset Story to Day 1", target: self, action: #selector(resetStory(_:)))
        let doneButton = NSButton(title: "Done", target: self, action: #selector(close(_:)))
        doneButton.keyEquivalent = "\r"

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3

        let stack = NSStackView(views: [
            title, statusLabel, importButton, soundCheckbox, resetButton, doneButton,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        window.contentView = NSView(frame: window.frame)
        window.contentView!.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
        ])
    }

    private func refreshStatus() {
        statusLabel.textColor = .secondaryLabelColor
        guard let folder = AssetLocator.find() else {
            statusLabel.stringValue = "Johnny needs RESOURCE.MAP and RESOURCE.001 from the original "
                + "screensaver. Choose them, their folder or a zip."
            return
        }
        if (try? ResourceLibrary.playable(directory: folder)) != nil {
            statusLabel.stringValue = "The game files are here. Johnny is ready."
        } else {
            statusLabel.textColor = .systemRed
            statusLabel.stringValue = EngineError.damagedInstallMessage
        }
    }

    @objc private func toggleSound(_ sender: NSButton) {
        settings.soundEnabled = sender.state == .on
    }

    @objc private func importAssets(_ sender: NSButton) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose RESOURCE.MAP and RESOURCE.001, their folder or a zip"
        panel.prompt = "Import"

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            // Set the result message last: calling refreshStatus() after
            // it would immediately overwrite the outcome.
            do {
                // The files are checked before anything is replaced.
                try AssetLocator.importAssets(picked: panel.urls)
                self.statusLabel.textColor = .secondaryLabelColor
                self.statusLabel.stringValue = "Imported. Johnny is ready."
            } catch {
                self.statusLabel.textColor = .systemRed
                let kept = AssetLocator.find() != nil ? " The files you had are still in place." : ""
                self.statusLabel.stringValue = EngineError.importMessage(for: error) + kept
            }
        }
    }

    @objc private func resetStory(_ sender: NSButton) {
        settings.resetStory()
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "Story reset — Johnny starts over on day 1."
    }

    @objc private func close(_ sender: NSButton) {
        window.sheetParent?.endSheet(window)
    }
}
