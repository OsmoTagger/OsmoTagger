import UIKit

extension OSMAnyObject {
    @MainActor
    func listContent() -> UIListContentConfiguration {
        let tags = properties
        let client = PresetClient()
        let item = client.getItemsFromTags(properties: tags).first.flatMap { client.getItemFromPath(path: $0) }
        let name = tags["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasName = name?.isEmpty == false
        var content = UIListContentConfiguration.subtitleCell()
        content.text = hasName ? name : item?.name ?? type.displayName
        content.textProperties.numberOfLines = 0
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        let number = id < 0 ? "New \(type.displayName.lowercased())" : "\(type.displayName) #\(id)"
        content.secondaryText = [hasName ? item?.name : nil, number].compactMap { $0 }.joined(separator: " · ")
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        content.image = item?.icon.flatMap { UIImage(named: $0) } ?? UIImage(named: type.iconName)
        content.imageProperties.maximumSize = CGSize(width: 30, height: 30)
        content.imageProperties.reservedLayoutSize = CGSize(width: 32, height: 32)
        content.directionalLayoutMargins.top = 12
        content.directionalLayoutMargins.bottom = 12
        return content
    }
}
