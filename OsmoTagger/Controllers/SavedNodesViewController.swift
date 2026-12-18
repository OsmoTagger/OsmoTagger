import UIKit

final class SavedNodesViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource, UITextFieldDelegate {
    weak var delegate: UpdateSourceDataProtocol?
    private let store: DraftStore
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let comment = UITextField()
    private let commentCell = UITableViewCell()
    private let publish = UIButton(configuration: .filled())
    private var groups: [(action: Draft.Action, items: [Draft])] = []
    private var selected = Set<OSMObjectID>()
    private var publishing = false
    private lazy var selectAll = UIBarButtonItem(title: "Select all", style: .plain, target: self, action: #selector(toggleAll))

    init(store: DraftStore) {
        self.store = store
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Changes"
        navigationItem.leftBarButtonItem = selectAll
        comment.font = .preferredFont(forTextStyle: .body)
        comment.adjustsFontForContentSizeCategory = true
        comment.accessibilityLabel = "Changeset comment"
        comment.returnKeyType = .done
        comment.delegate = self
        comment.clearButtonMode = .whileEditing
        comment.translatesAutoresizingMaskIntoConstraints = false
        commentCell.selectionStyle = .none
        commentCell.contentView.addSubview(comment)
        let margins = commentCell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            comment.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            comment.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            comment.topAnchor.constraint(equalTo: margins.topAnchor),
            comment.bottomAnchor.constraint(equalTo: margins.bottomAnchor),
            comment.heightAnchor.constraint(greaterThanOrEqualToConstant: 30),
        ])

        publish.configuration?.cornerStyle = .large
        publish.configuration?.imagePadding = 8
        publish.configuration?.image = UIImage(systemName: "arrow.up.circle.fill")
        publish.addTarget(self, action: #selector(confirmPublication), for: .touchUpInside)
        publish.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(publish)
        let bottom = publish.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            publish.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            publish.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            publish.heightAnchor.constraint(greaterThanOrEqualToConstant: 50),
            publish.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor, constant: -12),
            bottom,
        ])
        setupList(tableView, bottom: publish.topAnchor)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SavedNodeCell.self, forCellReuseIdentifier: "draft")
        selected = Set(store.changes.keys)
        NotificationCenter.default.addObserver(self, selector: #selector(reloadChanges), name: .presetsLoaded, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        reloadChanges()
    }

    @objc private func reloadChanges() {
        selected.formIntersection(store.changes.keys)
        groups = Draft.Action.allCases.compactMap { action in
            let items = store.changes.values.filter { $0.action == action }.sorted {
                ($0.object.id, $0.object.type) < ($1.object.id, $1.object.type)
            }
            return items.isEmpty ? nil : (action, items)
        }
        let empty = groups.isEmpty
        if empty {
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .body)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
            label.textAlignment = .center
            label.textColor = .secondaryLabel
            label.text = store.readError == nil ? "No pending changes\n\nEdit a map object or add a point.\nYour edits will appear here." : "Could not read saved changes.\nThe original files have been preserved."
            tableView.backgroundView = label
        } else {
            tableView.backgroundView = nil
        }
        navigationItem.leftBarButtonItem = empty ? nil : selectAll
        publish.isHidden = empty
        updateControls()
        tableView.reloadData()
    }

    private func updateControls() {
        selectAll.title = selected.count == store.changes.count ? "Deselect all" : "Select all"
        let drafts = selected.compactMap { store.changes[$0] }
        let summary = Publication.summary(for: drafts)
        comment.placeholder = drafts.isEmpty ? "Describe your changes" : summary
        comment.accessibilityHint = drafts.isEmpty ? nil : "Default comment is \(summary)."
        publish.isEnabled = !publishing && !selected.isEmpty
        publish.configuration?.showsActivityIndicator = publishing
        let count = drafts.count
        publish.configuration?.title = publishing ? "Publishing…" : count == 0 ? "Select changes" : "Publish \(count) change\(count == 1 ? "" : "s")"
    }

    @objc private func toggleAll() {
        selected = selected.count == store.changes.count ? [] : Set(store.changes.keys)
        updateControls()
        tableView.reloadSections(IndexSet(1 ..< (groups.count + 1)), with: .none)
    }

    func numberOfSections(in _: UITableView) -> Int { groups.isEmpty ? 0 : groups.count + 1 }

    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : groups[section - 1].items.count
    }

    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard section != 0 else { return "Changeset comment" }
        let group = groups[section - 1]
        return "\(group.action.rawValue) · \(group.items.count)"
    }

    func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        let destination = AppSettings.settings.isDevServer ? "Publishing to the OpenStreetMap test server." : "Selected changes will be public on OpenStreetMap."
        return "Tap a row to compare tags. \(destination)"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 { return commentCell }
        let cell = tableView.dequeueReusableCell(withIdentifier: "draft", for: indexPath) as! SavedNodeCell
        let draft = groups[indexPath.section - 1].items[indexPath.row]
        let id = draft.object.objectID
        cell.configure(draft, selected: selected.contains(id))
        cell.onToggle = { [weak self, weak cell] in
            guard let self, !self.publishing else { return }
            if !self.selected.insert(id).inserted { self.selected.remove(id) }
            cell?.configure(draft, selected: self.selected.contains(id))
            self.updateControls()
        }
        return cell
    }

    func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard indexPath.section > 0 else { comment.becomeFirstResponder(); return }
        let draft = groups[indexPath.section - 1].items[indexPath.row]
        navigationController?.pushViewController(EditObjectViewController(object: draft.object, store: store, review: true), animated: true)
    }

    func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let draft = groups[indexPath.section - 1].items[indexPath.row]
        let action = UIContextualAction(style: .destructive, title: draft.isDeletion ? "Restore" : "Discard") { [weak self] _, _, done in
            guard let self else { done(false); return }
            do {
                try self.store.discard(draft.object.objectID)
                done(true)
                self.reloadChanges()
            } catch {
                done(false)
                self.showAction(message: error.localizedDescription, addAlerts: [])
            }
        }
        action.image = UIImage(systemName: "arrow.uturn.backward")
        let config = UISwipeActionsConfiguration(actions: [action])
        config.performsFirstActionWithFullSwipe = false
        return config
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder() }

    @objc private func confirmPublication() {
        view.endEditing(true)
        let deletions = selected.filter { store.changes[$0]?.isDeletion == true }.count
        guard deletions > 0 else { sendSelection(); return }
        let action = UIAlertAction(title: "Publish", style: .destructive) { [weak self] _ in self?.sendSelection() }
        showAction(message: "This will delete \(deletions) object\(deletions == 1 ? "" : "s") from OpenStreetMap.",
                   addAlerts: [UIAlertAction(title: "Cancel", style: .cancel), action])
    }

    private func setPublishing(_ busy: Bool) {
        publishing = busy
        navigationController?.isModalInPresentation = busy
        navigationController?.navigationBar.isUserInteractionEnabled = !busy
        tableView.isUserInteractionEnabled = !busy
        updateControls()
    }

    private func sendSelection() {
        guard !publishing, !selected.isEmpty else { return }
        let selection = selected
        let text = comment.text ?? ""
        setPublishing(true)
        Task {
            defer { setPublishing(false) }
            do {
                try await store.publish(selection, comment: text, send: OsmClient.client.sendObjects)
                comment.text = nil
                selected.removeAll()
                reloadChanges()
                delegate?.updateSourceData()
                if store.changes.isEmpty { closeSheet() }
                Alert.showAlert("Changes published", isBad: false)
            } catch {
                if case DraftStore.StoreError.cleanup = error {
                    reloadChanges()
                    delegate?.updateSourceData()
                }
                showAction(message: error.localizedDescription, addAlerts: [])
            }
        }
    }
}
