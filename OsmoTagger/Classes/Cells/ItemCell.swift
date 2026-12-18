import UIKit

final class ItemCell: UITableViewCell {
    private let menuButton = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        menuButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        menuButton.setImage(UIImage(systemName: "chevron.up.chevron.down"), for: .normal)
        menuButton.showsMenuAsPrimaryAction = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, value: String? = nil, symbol: String? = nil,
                   checked: Bool? = nil, link: Bool = false, menu: UIMenu? = nil) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.secondaryText = value
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        if let checked {
            content.image = UIImage(systemName: checked ? "checkmark.circle.fill" : "circle")
            content.imageProperties.tintColor = checked ? .systemBlue : .secondaryLabel
        } else if let symbol {
            content.image = UIImage(systemName: symbol)
        }
        contentConfiguration = content
        accessoryType = link ? .disclosureIndicator : .none
        if checked == true { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
        menuButton.menu = menu
        menuButton.accessibilityLabel = "Choose \(title)"
        accessoryView = menu == nil ? nil : menuButton
        selectionStyle = value == nil && symbol == nil && !link && checked == nil ? .none : .default
    }
}
