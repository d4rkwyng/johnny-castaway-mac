//
//  Johnny Castaway for iOS/iPadOS — plays the game files, or the empty island until there are any.
//

import UIKit
import JohnnyKit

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
                self?.playSample(notice: notice)
            }
        }
    }

    /// `island` is the crab's, for somebody who has just added the game files: they see the castaway arrive there first.
    private func play(_ assets: InstalledAssets, arrivingOn island: InstalledAssets? = nil) {
        show(PlayerViewController(assets: assets, importer: importer, arrivalIsland: island, onRemoval: { [weak self] in
            self?.playSample(notice: nil)
        }))
    }

    /// `notice` explains why the files are asked for again.
    private func playSample(notice: String?) {
        guard let folder = Bundle.main.url(forResource: "Sample", withExtension: nil),
              let sample = try? SampleIsland.load(from: folder)
        else { return showWelcome(notice: notice) }
        show(PlayerViewController(assets: sample, importer: importer, notice: notice) { [weak self] assets in
            self?.play(assets, arrivingOn: sample)
        } onRemoval: { [weak self] in
            self?.playSample(notice: nil)
        })
    }

    /// Only if the sample can't be read.
    private func showWelcome(notice: String?) {
        show(ImportViewController(importer: importer, isWelcome: true, notice: notice) { [weak self] assets in
            self?.play(assets)
        } onRemoved: { [weak self] in
            self?.playSample(notice: nil)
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
    /// JC_NO_SOUND then takes the sounds out again,
    /// JC_RESET starts from a clean install, JC_DAMAGED from a broken one.
    nonisolated private static func importFromLaunchEnvironment(_ importer: AssetImporter) {
        let env = ProcessInfo.processInfo.environment
        if env["JC_RESET"] != nil {
            try? FileManager.default.removeItem(at: importer.installDirectory)
            importer.discardPending()
            for key in StoryKeeper.allKeys + PictureLook.allKeys + ["soundOff", "controlsHintSeen"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            StoryKeeper.forgetSample()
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
            if env["JC_NO_SOUND"] != nil {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: importer.installDirectory.path)) ?? []
                for name in names where name.hasPrefix("sound") {
                    try? FileManager.default.removeItem(at: importer.installDirectory.appendingPathComponent(name))
                }
            }
        }
    }
    #endif

    override var childForStatusBarHidden: UIViewController? { current }
    override var childForStatusBarStyle: UIViewController? { current }
    override var childForHomeIndicatorAutoHidden: UIViewController? { current }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
}
