import UIKit

final class EditObjectViewController: TagEditingViewController, UITableViewDelegate, UITableViewDataSource {
    private var object: OSMAnyObject { session.object }
    private var tags: [(key: String, value: String)] = []
    private var related: [ItemPath] = []
    private var changes: [TagChange] = []
    private var reviewing: Bool
    private var offerPresets = false
    private var compactActions = false

    init(object: OSMAnyObject, store: DraftStore? = nil, review: Bool = false) {
        reviewing = review
        offerPresets = !review && object.id < 0 && object.tag.isEmpty
        super.init(session: TagEditSession(object: object, store: store ?? AppSettings.settings.drafts))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(KeyValueEditCell.self, forCellReuseIdentifier: "tag")
        tableView.register(TagChangeCell.self, forCellReuseIdentifier: "change")
        tableView.register(SimpleCell.self, forCellReuseIdentifier: "preset")
        navigationItem.backButtonDisplayMode = .minimal
        NotificationCenter.default.addObserver(self, selector: #selector(presetsLoaded), name: .presetsLoaded, object: nil)
        observeSession()
        refreshTags()
    }

    private func observeSession() {
        // Preset sheets can leave the presenting editor visible.
        session.didChange = { [weak self] in
            guard let self, self.presentedViewController != nil || self.navigationController?.presentedViewController != nil else { return }
            self.refreshTags()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(false, animated: animated)
        AppSettings.settings.editableObject = object.vector
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if offerPresets { showPresets() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent || navigationController?.isBeingDismissed == true {
            AppSettings.settings.editableObject = nil
        }
    }

    func updateViewController(newObject: OSMAnyObject) {
        guard finishInput() else { return }
        guard newObject.objectID != object.objectID else { return }
        replaceSession(TagEditSession(object: newObject, store: session.store))
        observeSession()
        reviewing = false
        AppSettings.settings.editableObject = newObject.vector
        refreshTags()
        if object.id < 0 && session.tags.isEmpty { showPresets() }
    }

    @objc private func presetsLoaded() {
        if !isEditingTag { refreshTags() }
    }

    override func refreshTags() {
        let client = PresetClient()
        let paths = client.getItemsFromTags(properties: session.tags)
        title = session.tags["name"] ?? paths.first?.item ?? object.type.displayName
        tags = session.tags.sorted { $0.key < $1.key }
        changes = session.draft?.tagChanges ?? []
        related = []
        if session.isDeleted { reviewing = true }
        if !reviewing {
            var links = Set(paths)
            for path in paths {
                guard let item = client.getItemFromPath(path: path) else { continue }
                for case let .presetLink(name) in item.elements {
                    if let linked = client.getItemFromName(name: name)?.path { links.insert(linked) }
                }
            }
            related = links.sorted()
        }
        configureActions()
        super.refreshTags()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let compact = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || view.bounds.width < 375
        if compact != compactActions {
            compactActions = compact
            configureActions()
        }
    }

    private func mapButton() -> UIBarButtonItem {
        let button = UIBarButtonItem(image: UIImage(systemName: "map"), style: .plain, target: self, action: #selector(showMap))
        button.accessibilityLabel = "Show on map"
        button.isEnabled = !object.vectorString.isEmpty
        return button
    }

    private func configureActions() {
        let leading = UIBarButtonItem(systemItem: .flexibleSpace)
        let trailing = UIBarButtonItem(systemItem: .flexibleSpace)
        if session.isDeleted {
            toolbarItems = [mapButton(), leading, UIBarButtonItem(title: "Undo deletion", style: .done, target: self, action: #selector(discard))]
            rightButtons = []
            return
        }
        let left: UIBarButtonItem
        let right: UIBarButtonItem
        if reviewing {
            left = mapButton()
            right = UIBarButtonItem(title: "Edit tags", style: .done, target: self, action: #selector(switchMode))
        } else {
            left = UIBarButtonItem(title: "Presets", style: .plain, target: self, action: #selector(showPresets))
            right = UIBarButtonItem(title: "Add tag", style: .done, target: self, action: #selector(addTag))
        }
        if compactActions {
            right.accessibilityLabel = right.title
            right.title = nil
            right.image = UIImage(systemName: reviewing ? "pencil" : "plus")
        }
        toolbarItems = [left, leading] + historyButtons + [trailing, right]
        var actions: [UIAction] = []
        if session.draft != nil {
            if !reviewing {
                actions.append(UIAction(title: "Review changes", image: UIImage(systemName: "list.bullet.rectangle")) { [weak self] _ in
                    self?.switchMode()
                })
            }
            actions.append(UIAction(title: "Discard changes", image: UIImage(systemName: "arrow.uturn.backward"), attributes: .destructive) { [weak self] _ in
                self?.confirmDiscard()
            })
        }
        if object.id > 0 {
            actions.append(UIAction(title: "Delete object", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.confirmDelete()
            })
        }
        let more = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: actions))
        more.accessibilityLabel = "Object actions"
        rightButtons = actions.isEmpty ? [] : [more]
    }

    @objc private func showMap() {
        AppSettings.settings.editableObject = object.vector
        if let sheet = navigationController?.sheetPresentationController {
            sheet.animateChanges { sheet.selectedDetentIdentifier = .medium }
        }
    }

    @objc private func switchMode() {
        guard finishInput() else { return }
        reviewing.toggle()
        refreshTags()
    }

    @objc private func showPresets() {
        guard finishInput() else { return }
        offerPresets = false
        present(UINavigationController(rootViewController: CategoryViewController(session: session)), animated: true)
    }

    private func confirmDelete() {
        guard finishInput() else { return }
        let delete = UIAlertAction(title: "Mark for deletion", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.session.store.markForDeletion(self.object)
                self.leaveEditor()
            } catch {
                self.showAction(message: error.localizedDescription, addAlerts: [])
            }
        }
        showAction(message: "Delete \(object.type.displayName.lowercased()) #\(object.id) when you publish? This replaces your local edits.",
                   addAlerts: [UIAlertAction(title: "Cancel", style: .cancel), delete])
    }

    private func confirmDiscard() {
        guard finishInput() else { return }
        let action = UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in self?.discard() }
        showAction(message: "Discard your edits to this object?", addAlerts: [UIAlertAction(title: "Cancel", style: .cancel), action])
    }

    @objc private func discard() {
        do {
            try session.discard()
            if object.id < 0 { leaveEditor(); return }
            reviewing = false
            refreshTags()
        } catch {
            showAction(message: error.localizedDescription, addAlerts: [])
        }
    }

    private func leaveEditor() {
        if navigationController?.viewControllers.first === self {
            closeSheet()
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    @objc private func addTag() {
        guard finishInput() else { return }
        beginInput(at: IndexPath(row: tags.count, section: 0), key: nil)
    }

    func numberOfSections(in _: UITableView) -> Int { related.isEmpty ? 1 : 2 }

    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard section == 0 else { return "Presets" }
        let number = object.id < 0 ? "New point" : "\(object.type.displayName) #\(object.id)"
        if session.isDeleted { return "Delete · \(number)" }
        return reviewing ? "Changes · \(number)" : number
    }

    func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        if session.isDeleted { return "Publishing will delete this object and all of its tags." }
        if reviewing {
            if changes.isEmpty { return "No pending changes. Tap Undo to bring back your last edit." }
            return "− Previous value     + New value\nTap the arrow beside a tag to revert only that change."
        }
        if tags.isEmpty && !isAdding { return "Choose a preset or add a tag to describe this object." }
        return "Edits are saved on this device until you publish."
    }

    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 1 { return related.count }
        return reviewing ? changes.count : tags.count + (isAdding ? 1 : 0)
    }

    func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        if let cell = inputCell(at: path) { return cell }
        if path.section == 1 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "preset", for: path) as! SimpleCell
            cell.configureForEditObject(data: .item(path: related[path.row]))
            return cell
        }
        if reviewing {
            let change = changes[path.row]
            let cell = tableView.dequeueReusableCell(withIdentifier: "change", for: path) as! TagChangeCell
            cell.configure(change, canRevert: !session.isDeleted)
            cell.onRevert = { [weak self] in
                guard let self else { return }
                self.performEdit { try self.session.set(change.before, for: change.key) }
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "tag", for: path) as! KeyValueEditCell
        let tag = tags[path.row]
        cell.configure(data: .key(key: tag.key, value: tag.value))
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: true)
        guard !reviewing else { return }
        if let cell = inputCell(at: path) { cell.focus(); return }
        if path.section == 0 {
            let key = tags[path.row].key
            guard finishInput(), let row = tags.firstIndex(where: { $0.key == key }) else { return }
            beginInput(at: IndexPath(row: row, section: 0), key: key, title: AppSettings.settings.catalog?.index.title(for: key))
        } else {
            let itemPath = related[path.row]
            guard finishInput(), let item = PresetClient().getItemFromPath(path: itemPath) else { return }
            RecentPresets().record(itemPath)
            let fields = ItemTagsViewController(item: item, session: session)
            present(UINavigationController(rootViewController: fields), animated: true)
        }
    }

    func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        guard !isEditingTag, !reviewing, path.section == 0 else { return nil }
        let key = tags[path.row].key
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            guard let self else { done(false); return }
            done(self.performEdit { try self.session.set(nil, for: key) })
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
}
