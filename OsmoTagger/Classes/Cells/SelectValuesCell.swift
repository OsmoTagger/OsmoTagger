import UIKit

final class SelectValuesCell: UITableViewCell {
    func configure(_ value: String, checked: Bool) {
        var content = defaultContentConfiguration()
        content.text = value
        contentConfiguration = content
        accessoryType = checked ? .checkmark : .none
        if checked { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
    }
}
