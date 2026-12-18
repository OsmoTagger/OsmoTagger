import UIKit

final class SavedNodeCell: UITableViewCell {
    private let toggle = UIButton(type: .system)
    var onToggle: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        toggle.frame.size = CGSize(width: 44, height: 44)
        toggle.setPreferredSymbolConfiguration(.init(pointSize: 23, weight: .medium), forImageIn: .normal)
        toggle.addTarget(self, action: #selector(toggleSelection), for: .touchUpInside)
        accessoryView = toggle
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ draft: Draft, selected: Bool) {
        let content = draft.object.listContent()
        contentConfiguration = content
        let action = selected ? "Exclude from publication" : "Include in publication"
        toggle.setImage(UIImage(systemName: selected ? "checkmark.circle.fill" : "circle"), for: .normal)
        toggle.tintColor = selected ? .systemBlue : .tertiaryLabel
        toggle.accessibilityLabel = action
        accessibilityLabel = [content.text, content.secondaryText].compactMap { $0 }.joined(separator: ", ")
        accessibilityValue = selected ? "Selected" : "Not selected"
        accessibilityHint = "Opens the object editor."
        accessibilityCustomActions = [UIAccessibilityCustomAction(name: action, target: self, selector: #selector(toggleSelection))]
    }

    @objc private func toggleSelection() -> Bool {
        onToggle?()
        return true
    }
}
