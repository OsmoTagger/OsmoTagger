import UIKit

final class AuthViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource {
    private let settings = AppSettings.settings
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var user: OSMUser?
    private var busy = false
    private var signedIn = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "OpenStreetMap"
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        reloadAccount()
    }

    private func reloadAccount() {
        do {
            signedIn = try settings.token != nil
        } catch {
            signedIn = false
            showAction(message: error.localizedDescription, addAlerts: [])
        }
        if !signedIn { user = nil }
        tableView.reloadData()
    }

    func numberOfSections(in _: UITableView) -> Int { 2 }

    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 2 : signedIn ? 3 : 1
    }

    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "Server" : "Account"
    }

    func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            if !settings.drafts.changes.isEmpty { return "Publish or discard your pending changes before switching servers." }
            return settings.isDevServer ? "Changes go to the test server, which uses a separate account." : "Published edits are visible on OpenStreetMap."
        }
        return "Sign in on OpenStreetMap to publish changes. OsmoTagger does not receive your password."
    }

    func tableView(_: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.secondaryTextProperties.numberOfLines = 0
        if path.section == 0 {
            let test = path.row == 1
            content.text = test ? "Test server" : "OpenStreetMap"
            content.image = UIImage(systemName: test ? "hammer" : "globe")
            cell.accessoryType = settings.isDevServer == test ? .checkmark : .none
        } else if signedIn && path.row == 0 {
            content.image = UIImage(systemName: "person.crop.circle")
            content.text = user?.display_name ?? settings.userName ?? "Signed in"
            if let user { content.secondaryText = "User #\(user.id) · Joined \(user.account_created.prefix(10))" }
            cell.selectionStyle = .none
        } else if path.row == 2 {
            content.text = "Sign out"
            content.textProperties.color = .systemRed
        } else {
            content.text = signedIn ? "Refresh account" : "Sign in"
            content.textProperties.color = .systemBlue
            if busy {
                let spinner = UIActivityIndicatorView(style: .medium)
                spinner.startAnimating()
                cell.accessoryView = spinner
            }
        }
        cell.contentConfiguration = content
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard !busy else { return }
        if path.section == 0 {
            let test = path.row == 1
            guard test != settings.isDevServer else { return }
            guard settings.drafts.changes.isEmpty, settings.drafts.readError == nil, !OsmClient.client.isSigningIn else {
                showAction(message: "Finish signing in and resolve pending changes before switching servers.", addAlerts: [])
                return
            }
            settings.isDevServer = test
            user = nil
            reloadAccount()
        } else if path.row == 2 {
            do {
                try settings.setToken(nil)
                reloadAccount()
            } catch {
                showAction(message: error.localizedDescription, addAlerts: [])
            }
        } else if !signedIn || path.row == 1 {
            busy = true
            tableView.reloadData()
            Task {
                defer {
                    busy = false
                    reloadAccount()
                }
                do {
                    try await OsmClient.client.checkAuth()
                    user = try await OsmClient.client.getUserInfo().user
                } catch {
                    if view.window != nil { showAction(message: error.localizedDescription, addAlerts: []) }
                }
            }
        }
    }
}
