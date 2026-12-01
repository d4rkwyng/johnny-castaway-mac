//
//  Johnny Castaway for iOS/iPadOS — chooses the import screen or the player.
//  GPL-3.0-or-later; see LICENSE.
//

import UIKit
import JohnnyEngineUIKit

final class RootViewController: UIViewController {
    private var current: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        showContent()
    }

    func showContent() {
        let next: UIViewController
        if let dir = IOSAssets.find() {
            next = PlayerViewController(assetDir: dir)
        } else {
            next = ImportViewController { [weak self] in self?.showContent() }
        }
        if let old = current {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(next)
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(next.view)
        next.didMove(toParent: self)
        current = next
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
    }

    override var childForStatusBarHidden: UIViewController? { current }
    override var childForHomeIndicatorAutoHidden: UIViewController? { current }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
}
