//
//  Johnny Castaway for iOS/iPadOS — full-screen player.
//  Letterboxed aspect-fit 640x480, any orientation, screen kept awake
//  while playing, engine paused when the app leaves the foreground.
//  GPL-3.0-or-later; see LICENSE.
//

import UIKit
import JohnnyEngineUIKit

final class PlayerViewController: UIViewController {
    private let assetDir: URL
    private let johnny = JohnnyView()

    init(assetDir: URL) {
        self.assetDir = assetDir
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func loadView() { view = johnny }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        #if DEBUG
        // Debug aid for simulator screenshots (no rotate API in simctl).
        if ProcessInfo.processInfo.arguments.contains("-jcLandscape"),
           let scene = view.window?.windowScene {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { error in
                NSLog("Johnny: geometry update failed: %@", String(describing: error))
            }
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        #endif
        do {
            if !johnny.isRunning { try johnny.start(assetDir: assetDir) }
            johnny.setPaused(false)
        } catch {
            NSLog("Johnny: could not start: %@", String(describing: error))
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(resign),
                       name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(becomeActive),
                       name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        NotificationCenter.default.removeObserver(self)
        johnny.stop()
    }

    @objc private func resign() {
        johnny.setPaused(true)
        UIApplication.shared.isIdleTimerDisabled = false
    }
    @objc private func becomeActive() {
        johnny.setPaused(false)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
}
