//
//  Johnny Castaway for iOS/iPadOS — where the game files come from.
//

import UIKit

final class HelpViewController: UIViewController {
    static let guideURL = URL(string: "https://mindtricks.io/projects/johnny-castaway/pocket-castaway")!
    static let privacyURL = URL(string: "https://mindtricks.io/projects/johnny-castaway/privacy")!

    private let sections: [(String, String)] = [
        ("If you use Johnny on your Mac",
         "In the Mac app, choose File > Show Game Files in Finder. AirDrop all the files "
            + "it shows to this device, or copy them to iCloud Drive."),
        ("If you have the original installer",
         "johnnycastaway.exe holds everything, sound included. Copy it to this device as it is."),
        ("If you have the disk or an old PC",
         "Copy the screensaver's folder from the PC: RESOURCE.MAP and RESOURCE.001 are the pictures, "
            + "and SCRANTIC.SCR or SCRANTIC.EXE holds the sounds. The 1992 disk itself has them "
            + "compressed, so install it on an old PC first."),
        ("Then, on this device",
         "Tap Choose Files and pick the installer, the files, the folder they are in, or a zip of it. "
            + "They are copied into this app and stay on this device. To remove them again, tap the picture, "
            + "then ⋯ and Game Files."),
        ("If there is no sound",
         "RESOURCE.MAP and RESOURCE.001 hold none. Tap the picture, then the speaker, and choose "
            + "johnnycastaway.exe, SCRANTIC.SCR, or separate files named sound0.wav to sound24.wav."),
        ("Why aren't they included?",
         "The artwork is still copyrighted, so everyone brings their own copy."),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        title = "Getting the Files"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 6
        for (heading, body) in sections {
            let h = UILabel()
            h.text = heading
            h.font = .preferredFont(forTextStyle: .headline)
            h.accessibilityTraits.insert(.header)
            let b = UILabel()
            b.text = body
            b.font = .preferredFont(forTextStyle: .body)
            b.textColor = .secondaryLabel
            for l in [h, b] {
                l.numberOfLines = 0
                l.adjustsFontForContentSizeCategory = true
                stack.addArrangedSubview(l)
            }
            stack.setCustomSpacing(22, after: b)
        }
        var link = UIButton.Configuration.tinted()
        link.title = "Open the Help Page"
        link.image = UIImage(systemName: "safari")
        link.imagePadding = 8
        link.buttonSize = .large
        stack.addArrangedSubview(UIButton(configuration: link, primaryAction: UIAction { _ in
            UIApplication.shared.open(Self.guideURL)
        }))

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
