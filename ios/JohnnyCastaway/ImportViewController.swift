//
//  Johnny Castaway for iOS/iPadOS — first-run import screen.
//  GPL-3.0-or-later; see LICENSE.
//

import UIKit
import UniformTypeIdentifiers
import JohnnyEngineUIKit

final class ImportViewController: UIViewController, UIDocumentPickerDelegate {
    private let onImported: () -> Void
    private let status = UILabel()

    init(onImported: @escaping () -> Void) {
        self.onImported = onImported
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let title = UILabel()
        title.text = "Johnny Castaway"
        title.font = .systemFont(ofSize: 34, weight: .bold)
        title.textColor = .white
        title.textAlignment = .center

        let body = UILabel()
        body.text = """
        This app needs the original 1992 Sierra/Dynamix screensaver \
        files, which are not included and which you must supply yourself: \
        RESOURCE.MAP and RESOURCE.001. Optionally also the soundN.wav files.

        Select both files in the Files picker. They are copied into this \
        app only and never leave your device.
        """
        body.numberOfLines = 0
        body.font = .preferredFont(forTextStyle: .body)
        body.textColor = UIColor(white: 0.85, alpha: 1)
        body.textAlignment = .center

        var cfg = UIButton.Configuration.filled()
        cfg.title = "Import Files…"
        cfg.cornerStyle = .large
        let button = UIButton(configuration: cfg, primaryAction: UIAction { [weak self] _ in
            self?.pick()
        })

        status.numberOfLines = 0
        status.font = .preferredFont(forTextStyle: .footnote)
        status.textColor = .systemRed
        status.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [title, body, button, status])
        stack.axis = .vertical
        stack.spacing = 20
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        let g = view.safeAreaLayoutGuide
        let widthCap = stack.widthAnchor.constraint(lessThanOrEqualToConstant: 520)
        let fill = stack.widthAnchor.constraint(equalTo: g.widthAnchor, constant: -48)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: g.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: g.centerYAnchor),
            widthCap, fill,
        ])
    }

    private func pick() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        do {
            let matches = try IOSAssets.importFiles(from: urls)
            if !matches { NSLog("Johnny: imported files differ from the reference release (OK, parsed fine)") }
            onImported()
        } catch {
            status.text = error.localizedDescription
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }
}
