import UIKit

final class KeyValueEditCell: UITableViewCell {
    func configure(data: ItemElements) {
        guard case let .key(key, value) = data else { return }
        var content = UIListContentConfiguration.subtitleCell()
        let label = AppSettings.settings.catalog?.index.title(for: key)
        content.text = label.flatMap { $0.lowercased() == key ? nil : "\($0) · \(key)" } ?? key
        content.textProperties.numberOfLines = 0
        content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.textProperties.color = .secondaryLabel
        content.secondaryText = value
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .body)
        content.secondaryTextProperties.color = .label
        content.secondaryTextProperties.numberOfLines = 0
        content.image = key == WeeklyHours.key ? UIImage(systemName: "clock") : nil
        accessoryType = key == WeeklyHours.key ? .disclosureIndicator : .none
        contentConfiguration = content
    }
}
