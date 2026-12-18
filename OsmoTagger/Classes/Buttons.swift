import UIKit

class MapButton: UIButton {
    init(icon: String, label: String, title: String? = nil, primary: Bool = false) {
        super.init(frame: .zero)
        var style = UIButton.Configuration.filled()
        style.cornerStyle = .capsule
        style.baseBackgroundColor = primary ? .systemBlue : .secondarySystemGroupedBackground
        style.baseForegroundColor = primary ? .white : .label
        style.image = UIImage(systemName: icon)
        style.preferredSymbolConfigurationForImage = .init(pointSize: 17, weight: .semibold)
        style.title = title
        style.titleLineBreakMode = .byTruncatingTail
        style.imagePadding = title == nil ? 0 : 8
        style.contentInsets = .init(top: 0, leading: title == nil ? 0 : 16, bottom: 0, trailing: title == nil ? 0 : 16)
        configuration = style
        accessibilityLabel = label
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        if title == nil {
            let width = widthAnchor.constraint(equalToConstant: 48)
            width.priority = UILayoutPriority(999) // A hidden stack item collapses to zero.
            width.isActive = true
        }
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

final class SavedObjectButton: MapButton {
    private let badge = UILabel()

    init() {
        super.init(icon: "tray.full", label: "Review changes")
        badge.font = .monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        badge.textAlignment = .center
        badge.backgroundColor = .systemBlue
        badge.textColor = .white
        badge.layer.cornerRadius = 10
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badge)
        NSLayoutConstraint.activate([
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 4),
            badge.topAnchor.constraint(equalTo: topAnchor, constant: -4),
            badge.heightAnchor.constraint(equalToConstant: 20),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
        ])
        update(count: AppSettings.settings.drafts.changes.count)
    }

    func update(count: Int) {
        badge.isHidden = count == 0
        badge.text = count > 99 ? " 99+ " : " \(count) "
        accessibilityValue = "\(count) pending change\(count == 1 ? "" : "s")"
    }
}
