import UIKit

final class KeyValueEditCell: UITableViewCell {
    func configure(data: ItemElements) {
        guard case let .key(key, value) = data else { return }
        var content = UIListContentConfiguration.subtitleCell()
        content.text = key
        content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.textProperties.color = .secondaryLabel
        content.secondaryText = value
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
        content.secondaryTextProperties.color = .label
        content.secondaryTextProperties.numberOfLines = 0
        contentConfiguration = content
    }
}
