//
//  Johnny Castaway for iOS/iPadOS — chooses the welcome screen or the player.
//  GPL-3.0-or-later; see LICENSE.
//

import UIKit
import JohnnyEngineUIKit

final class RootViewController: UIViewController {
    private let importer = AssetImporter()
    private var current: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        // Reading the game files takes a moment; don't hold up the launch.
        let importer = self.importer
        Task { [weak self] in
            let (assets, notice) = await Task.detached(priority: .userInitiated) {
                () -> (InstalledAssets?, String?) in
                #if DEBUG
                Self.importFromLaunchEnvironment(importer)
                #endif
                let assets = importer.load()
                return (assets, assets == nil ? importer.damagedInstallMessage : nil)
            }.value
            if let assets {
                self?.play(assets)
            } else {
                self?.showWelcome(notice: notice)
            }
        }
    }

    private func play(_ assets: InstalledAssets) {
        show(PlayerViewController(assets: assets, importer: importer))
    }

    private func showWelcome(notice: String?) {
        show(ImportViewController(importer: importer, isWelcome: true, notice: notice) { [weak self] assets in
            self?.play(assets)
        })
    }

    private func show(_ next: UIViewController) {
        let old = current
        old?.willMove(toParent: nil)
        addChild(next)
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(next.view)
        next.didMove(toParent: self)
        current = next
        if let old {
            next.view.alpha = 0
            UIView.animate(withDuration: 0.4) {
                next.view.alpha = 1
            } completion: { _ in
                old.view.removeFromSuperview()
                old.removeFromParent()
            }
        }
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        UIAccessibility.post(notification: .screenChanged, argument: next.view)
    }

    #if DEBUG
    /// Simulator testing: JC_ASSET_DIR imports from a folder on the Mac,
    /// JC_RESET starts from a clean install, JC_DAMAGED from a broken one.
    nonisolated private static func importFromLaunchEnvironment(_ importer: AssetImporter) {
        let env = ProcessInfo.processInfo.environment
        if env["JC_RESET"] != nil {
            try? FileManager.default.removeItem(at: importer.installDirectory)
            importer.discardPending()
            for key in ["storyCurrentDay", "storyLastDate", "soundOff", "controlsHintSeen"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        if env["JC_DAMAGED"] != nil {
            try? FileManager.default.createDirectory(
                at: importer.installDirectory, withIntermediateDirectories: true)
            for name in AssetImporter.requiredFiles {
                try? Data([0]).write(to: importer.installDirectory.appendingPathComponent(name))
            }
        }
        if let dir = env["JC_ASSET_DIR"] {
            _ = try? importer.add([URL(fileURLWithPath: dir)])
        }
    }
    #endif

    override var childForStatusBarHidden: UIViewController? { current }
    override var childForStatusBarStyle: UIViewController? { current }
    override var childForHomeIndicatorAutoHidden: UIViewController? { current }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
}
