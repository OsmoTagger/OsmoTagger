//
//  LogsViewController.swift
//  OsmoTagger
//
//  Created by Аркадий Торвальдс on 20.09.2023.
//

import UIKit

class LogsViewController: SheetViewController {
    var tableView = UITableView()
    let cellId = "cell"
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        title = "App logs"
        let share = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(tapShare))
        rightButtons = [share]
        setTableView()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        tableView.reloadData()
        guard let last = AppSettings.settings.logs.indices.last else { return }
        tableView.scrollToRow(at: IndexPath(row: last, section: 0), at: .bottom, animated: false)
    }

    private func setTableView() {
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 50
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(StretchableCell.self, forCellReuseIdentifier: cellId)
        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }
    
    @objc private func tapShare(_ sender: UIBarButtonItem) {
        let text = AppSettings.settings.logs.joined(separator: "\n")
        let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = sender
        present(activity, animated: true)
    }
}

extension LogsViewController: UITableViewDelegate, UITableViewDataSource {
    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int {
        return AppSettings.settings.logs.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: cellId, for: indexPath) as? StretchableCell else {
            return UITableViewCell()
        }
        let log = AppSettings.settings.logs[indexPath.row]
        cell.configure(log)
        return cell
    }
    
    func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        let log = AppSettings.settings.logs[indexPath.row]
        let pasteboard = UIPasteboard.general
        pasteboard.string = log
        Alert.showAlert("Value copied", isBad: false)
    }
}
