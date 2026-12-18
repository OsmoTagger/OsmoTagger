import UIKit

final class TagChangeCell: UITableViewCell {
    private static let removed = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemRed : UIColor(red: 0.72, green: 0.13, blue: 0.14, alpha: 1)
    }
    private static let added = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGreen : UIColor(red: 0, green: 0.43, blue: 0.23, alpha: 1)
    }

    private let revert = UIButton(type: .system)
    var onRevert: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        revert.frame.size = CGSize(width: 44, height: 44)
        revert.setImage(UIImage(systemName: "arrow.uturn.backward.circle"), for: .normal)
        revert.setPreferredSymbolConfiguration(.init(pointSize: 22), forImageIn: .normal)
        revert.addAction(UIAction { [weak self] _ in self?.onRevert?() }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ change: TagChange, canRevert: Bool) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = change.key
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.textProperties.numberOfLines = 0
        let text = NSMutableAttributedString()
        var spoken = [change.key]
        if let before = change.before {
            text.append(NSAttributedString(string: "−  \(before)", attributes: [.foregroundColor: Self.removed]))
            spoken.append("Removed \(before)")
        }
        if let after = change.after {
            if text.length > 0 { text.append(NSAttributedString(string: "\n")) }
            text.append(NSAttributedString(string: "+  \(after)", attributes: [.foregroundColor: Self.added]))
            spoken.append("Added \(after)")
        }
        content.secondaryAttributedText = text
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
        content.secondaryTextProperties.numberOfLines = 0
        content.textToSecondaryTextVerticalPadding = 6
        content.directionalLayoutMargins.top = 12
        content.directionalLayoutMargins.bottom = 12
        contentConfiguration = content
        accessibilityLabel = spoken.joined(separator: ", ")
        revert.accessibilityLabel = "Revert \(change.key)"
        accessoryView = canRevert ? revert : nil
        accessibilityCustomActions = canRevert ? [UIAccessibilityCustomAction(name: "Revert \(change.key)") { [weak self] _ in
            guard let revert = self?.onRevert else { return false }
            revert()
            return true
        }] : nil
    }
}
