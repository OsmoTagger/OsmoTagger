import UIKit

final class CategoryCell: UITableViewCell {
    func configure(_ data: CategoryTableData, showPath: Bool, active: ItemPath?) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = data.text
        content.textProperties.numberOfLines = 0
        if let path = data.path, showPath {
            let location = [path.category, path.group].compactMap { $0 }.joined(separator: " › ")
            if case let .item(preset) = data.type,
               let tag = preset.fixed.sorted(by: { $0.key < $1.key }).first {
                content.secondaryText = "\(location)\n\(tag.key)=\(tag.value)"
            } else {
                content.secondaryText = location
            }
            content.secondaryTextProperties.color = .secondaryLabel
            content.secondaryTextProperties.numberOfLines = 0
        }
        content.image = data.icon.flatMap { UIImage(named: $0) }
        content.imageProperties.maximumSize = CGSize(width: 26, height: 26)
        content.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 30)
        content.directionalLayoutMargins.top = 12
        content.directionalLayoutMargins.bottom = 12
        contentConfiguration = content
        switch data.type {
        case .item(let tags):
            accessoryType = active != nil && active == data.path ? .checkmark : tags.isEmpty ? .disclosureIndicator : .none
        default:
            accessoryType = .disclosureIndicator
        }
    }
}
