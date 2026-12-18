import UIKit

final class ScreenSettingsViewController: SheetViewController, UITableViewDataSource {
    private let settings = AppSettings.settings

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Map controls"
        let table = UITableView(frame: .zero, style: .insetGrouped)
        setupList(table)
        table.dataSource = self
        table.allowsSelection = false
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { 2 }

    func tableView(_: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        var content = cell.defaultContentConfiguration()
        let navigation = indexPath.row == 0
        content.text = navigation ? "Zoom and compass" : "Loaded area boundary"
        content.image = UIImage(systemName: navigation ? "plus.magnifyingglass" : "square.dashed")
        cell.contentConfiguration = content
        let control = UISwitch()
        control.accessibilityLabel = content.text
        control.isOn = navigation ? !settings.mapButtonsIsHidden : !settings.sourceFrameisHidden
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let self, let control else { return }
            if navigation {
                self.settings.mapButtonsIsHidden = !control.isOn
            } else {
                self.settings.sourceFrameisHidden = !control.isOn
            }
        }, for: .valueChanged)
        cell.accessoryView = control
        return cell
    }
}
