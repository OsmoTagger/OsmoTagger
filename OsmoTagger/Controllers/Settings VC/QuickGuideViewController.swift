import UIKit

final class QuickGuideViewController: SheetViewController, UITableViewDataSource {
    private let steps = [
        ("arrow.down.circle.fill", "Load an area", "Zoom to the street you want to edit. Tap Load area to get editable OpenStreetMap data around the map center."),
        ("hand.tap", "Edit an object", "Tap a point or an outline. Choose an object if several are nearby. Tap a tag to edit its value or swipe to remove it."),
        ("mappin.and.ellipse", "Add a point", "Tap Add point and move the map under the crosshair. Zoom in and load the area if prompted, then tap Place point."),
        ("tag", "Choose a preset", "Search for a place type to apply its tags, or use Add tag for a custom key and value. Edits are saved on this device."),
        ("tray.full", "Review changes", "Open the tray at the top right. Tap a circle to include or exclude a change. Swipe a row to discard an edit or undo a deletion."),
        ("arrow.up.circle.fill", "Publish", "Describe the changes and check the selected count. Tap Publish and sign in to OpenStreetMap if prompted."),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Quick guide"
        let table = UITableView(frame: .zero, style: .insetGrouped)
        setupList(table)
        table.dataSource = self
        table.allowsSelection = false
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { steps.count }

    func tableView(_: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        let (icon, name, detail) = steps[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.image = UIImage(systemName: icon)
        content.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 30)
        content.text = name
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryText = detail
        content.secondaryTextProperties.numberOfLines = 0
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.textToSecondaryTextVerticalPadding = 5
        content.directionalLayoutMargins.top = 16
        content.directionalLayoutMargins.bottom = 16
        cell.contentConfiguration = content
        return cell
    }
}
