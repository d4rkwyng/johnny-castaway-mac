//
//  Johnny Castaway for iOS/iPadOS — a calendar to pretend it's another day.
//

import UIKit

final class PretendDateViewController: UIViewController {
    private let picker = UIDatePicker()
    private let isPretending: Bool
    private let onChoose: (Date?) -> Void

    /// `onChoose` gets nil for going back to the real date.
    init(date: Date, isPretending: Bool, onChoose: @escaping (Date?) -> Void) {
        self.isPretending = isPretending
        self.onChoose = onChoose
        super.init(nibName: nil, bundle: nil)
        picker.date = date
        title = "Pretend It's…"
    }
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                self.finish(self.picker.date)
            })

        // The holidays are Gregorian dates, whichever calendar the device uses.
        picker.calendar = Calendar(identifier: .gregorian)
        picker.datePickerMode = .dateAndTime
        picker.preferredDatePickerStyle = .inline

        let note = UILabel()
        note.text = "Holidays and nights show as on that day. Your story day stays the same."
        note.font = .preferredFont(forTextStyle: .footnote)
        note.adjustsFontForContentSizeCategory = true
        note.textColor = .secondaryLabel
        note.textAlignment = .center
        note.numberOfLines = 0

        var config = UIButton.Configuration.tinted()
        config.title = "Use the Real Date"
        config.buttonSize = .large
        let realDate = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in self?.finish(nil) })
        realDate.isHidden = !isPretending

        let stack = UIStackView(arrangedSubviews: [picker, note, realDate])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Scrolls when it doesn't fit: phones in landscape, large text.
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        let fill = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -16),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 400),
            fill,
        ])
    }

    private func finish(_ date: Date?) {
        dismiss(animated: true)
        onChoose(date)
    }
}
