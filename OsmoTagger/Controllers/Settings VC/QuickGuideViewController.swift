import UIKit

final class QuickGuideViewController: SheetViewController, UITableViewDataSource {
    private let steps = [
        ("arrow.down.circle.fill", "Load an area", "Zoom to the street you want to edit. Tap Load area to get editable OpenStreetMap data around the map center."),
        ("hand.tap", "Edit an object", "Tap a point or an outline. Choose an object if several are nearby. Tap a tag to edit its value or swipe to remove it."),
        ("mappin.and.ellipse", "Add a point", "Tap Add point and move the map under the crosshair. Zoom in and load the area if prompted, then tap Place point."),
        ("tag", "Choose a preset", "Pick a recent preset or search by name or tag, such as coffee shop or amenity=cafe. Check any replacements before confirming."),
        ("plus.circle", "Add a tag", "Tap Add tag and enter a key and value. Tap a suggestion to fill the field. The checkmark saves the tag on this device."),
        ("clock", "Set opening hours", "Tap Opening hours or add opening_hours. Choose the days, set local times and add breaks. Use OSM text for seasonal hours or special dates. Tap Save to apply the schedule."),
        ("arrow.uturn.backward", "Undo or redo", "Use the arrows at the bottom to undo or redo edits while this object is open. Applying a preset counts as one edit."),
        ("tray.full", "Review changes", "Open the tray at the top right. Tap a row to compare tags and the arrow beside a tag to revert it. Swipe a row in the tray to discard the whole edit or undo a deletion."),
        ("arrow.up.circle.fill", "Publish", "Tap the circles to select changes. Describe your edits, check the selected count and tap Publish. Sign in to OpenStreetMap if prompted."),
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
