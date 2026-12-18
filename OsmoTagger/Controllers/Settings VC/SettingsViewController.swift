//
//  SettingsViewController.swift
//  OSM editor
//
//  Created by Arkadiy on 12.04.2023.
//

import UIKit

//  The main settings controller.
class SettingsViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource {
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var tableData: [SettingsTableData] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        navigationItem.backButtonDisplayMode = .minimal
        fillData()
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "setting")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        tableView.reloadData()
    }

    func fillData() {
        let general = SettingsTableData(name: nil, items: [
            SettingsCellData(icon: "person.crop.circle", text: "OpenStreetMap account", link: ""),
            SettingsCellData(icon: "slider.horizontal.3", text: "Map controls", link: ""),
            SettingsCellData(icon: "questionmark.circle", text: "Quick guide", link: ""),
            SettingsCellData(icon: "list.bullet.rectangle", text: "App logs", link: ""),
        ])
        tableData.append(general)
        
        let gitText = "OsmoTagger on GitHub"
        let support = SettingsTableData(name: "Development", items: [
            SettingsCellData(icon: "gitIcon.png", text: gitText, link: "https://github.com/OsmoTagger/OsmoTagger"),
        ])
        tableData.append(support)
        let osmText = "Map data © OpenStreetMap contributors"
        let glText = "Map rendering by GLMap"
        let osmiumText = "Data conversion by Osmium"
        let josmText = "Presets and images from JOSM"
        let second = SettingsTableData(name: "Credits", items: [
            SettingsCellData(icon: "osmIcon.jpg", text: osmText, link: "https://www.openstreetmap.org/copyright"),
            SettingsCellData(icon: "globusIcon.png", text: glText, link: "https://globus.software/"),
            SettingsCellData(icon: "osmiumIcon.png", text: osmiumText, link: "https://osmcode.org/"),
            SettingsCellData(icon: "josmIcon.png", text: josmText, link: "https://josm.openstreetmap.de/"),
        ])
        tableData.append(second)
        let licenseText = "GPLv3"
        let third = SettingsTableData(name: "License", items: [
            SettingsCellData(icon: "gnuIcon.png", text: licenseText, link: "https://www.gnu.org/licenses/gpl-3.0.html"),
        ])
        tableData.append(third)
    }
    
    func numberOfSections(in _: UITableView) -> Int {
        return tableData.count
    }
    
    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        return tableData[section].name
    }
    
    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        return tableData[section].items.count
    }
    
    func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        var vc: UIViewController
        switch indexPath.section {
        case 0:
            switch indexPath.row {
            case 0:
                vc = AuthViewController()
            case 1:
                vc = ScreenSettingsViewController()
            case 2:
                vc = QuickGuideViewController()
            case 3:
                vc = LogsViewController()
            default:
                return
            }
            navigationController?.pushViewController(vc, animated: true)
        default:
            let link = tableData[indexPath.section].items[indexPath.row].link
            guard let url = URL(string: link) else {
                showAction(message: "Error create url: \(link)", addAlerts: [])
                return
            }
            UIApplication.shared.open(url)
        }
    }
        
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "setting", for: indexPath)
        let data = tableData[indexPath.section].items[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = data.text
        content.image = UIImage(systemName: data.icon) ?? UIImage(named: data.icon)
        content.imageProperties.maximumSize = CGSize(width: 26, height: 26)
        content.imageProperties.reservedLayoutSize = CGSize(width: 30, height: 30)
        if indexPath == IndexPath(row: 0, section: 0) {
            let settings = AppSettings.settings
            let status = (try? settings.token) == nil ? "Signed out" : settings.userName ?? "Signed in"
            content.secondaryText = settings.isDevServer ? "\(status) · Test server" : status
            content.secondaryTextProperties.color = .secondaryLabel
        }
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }
}
