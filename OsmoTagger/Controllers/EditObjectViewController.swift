import UIKit

final class EditObjectViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource {
    private let store = AppSettings.settings.drafts
    private var object: OSMAnyObject
    private var properties: [String: String]
    private var activePath: ItemPath?
    private var sections: [EditSectionData] = []
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var offerPresets = false
    private var isDeleted: Bool { store.changes[object.objectID]?.isDeletion == true }

    init(object: OSMAnyObject) {
        self.object = object
        properties = object.properties
        offerPresets = object.id < 0 && object.tag.isEmpty
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(KeyValueEditCell.self, forCellReuseIdentifier: "tag")
        tableView.register(SimpleCell.self, forCellReuseIdentifier: "preset")
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .presetsLoaded, object: nil)
        reload()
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
        object = newObject
        properties = newObject.properties
        AppSettings.settings.editableObject = newObject.vector
        reload()
        if object.id < 0 && properties.isEmpty { showPresets() }
    }

    @objc private func reload() {
        let client = PresetClient()
        let paths = client.getItemsFromTags(properties: properties)
        activePath = paths.first
        title = properties["name"] ?? activePath?.item ?? object.type.displayName
        navigationItem.backButtonDisplayMode = .minimal
        let tags = properties.sorted { $0.key < $1.key }.map { ItemElements.key(key: $0.key, value: $0.value) }
        let number = object.id < 0 ? "New point" : "\(object.type.displayName) #\(object.id)"
        sections = [EditSectionData(name: isDeleted ? "Marked for deletion" : number, items: tags)]
        if !isDeleted {
            var related = Set(paths)
            for path in paths {
                guard let item = client.getItemFromPath(path: path) else { continue }
                for case let .presetLink(name) in item.elements {
                    if let linked = client.getItemFromName(name: name)?.path { related.insert(linked) }
                }
            }
            if !related.isEmpty {
                sections.append(EditSectionData(name: "Presets", items: related.sorted().map { .item(path: $0) }))
            }
        }
        let space = UIBarButtonItem(systemItem: .flexibleSpace)
        if isDeleted {
            toolbarItems = [space, UIBarButtonItem(title: "Undo deletion", style: .done, target: self, action: #selector(discard)), space]
            rightButtons = []
        } else {
            toolbarItems = [
                UIBarButtonItem(title: "Presets", style: .plain, target: self, action: #selector(showPresets)), space,
                UIBarButtonItem(title: "Add tag", style: .done, target: self, action: #selector(addTag)),
            ]
            var actions: [UIAction] = []
            if store.changes[object.objectID] != nil {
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
        tableView.reloadData()
    }

    private func apply(_ updated: [String: String]) {
        guard properties != updated, !isDeleted else { return }
        do {
            try store.save(object, properties: updated)
            properties = updated
            reload()
        } catch {
            showAction(message: "Could not save this edit. \(error.localizedDescription)", addAlerts: [])
        }
    }

    @objc private func showPresets() {
        offerPresets = false
        let nav = CategoryNavigationController()
        nav.objectProperties = properties
        nav.callbackClosure = { [weak self] in self?.apply($0) }
        func category(_ name: String?, _ group: String?) -> UIViewController {
            CategoryViewController(categoryName: name, groupName: group, lastPreset: activePath, elementType: object.type)
        }
        var controllers = [category(nil, nil)]
        if let path = activePath {
            controllers.append(category(path.category, nil))
            if let group = path.group { controllers.append(category(path.category, group)) }
        }
        nav.viewControllers = controllers
        present(nav, animated: true)
    }

    private func confirmDelete() {
        let delete = UIAlertAction(title: "Mark for deletion", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try self.store.markForDeletion(self.object)
                self.leaveEditor()
            } catch {
                self.showAction(message: error.localizedDescription, addAlerts: [])
            }
        }
        showAction(message: "Delete \(object.type.displayName.lowercased()) #\(object.id) when you publish? This replaces your local edits.",
                   addAlerts: [UIAlertAction(title: "Cancel", style: .cancel), delete])
    }

    private func confirmDiscard() {
        let action = UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in self?.discard() }
        showAction(message: "Discard your edits to this object?", addAlerts: [UIAlertAction(title: "Cancel", style: .cancel), action])
    }

    @objc private func discard() {
        do {
            try store.discard(object.objectID)
            if object.id < 0 { leaveEditor(); return }
            properties = object.oldTags
            reload()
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

    @objc private func addTag() { editTag(key: nil) }

    private func editTag(key: String?) {
        presentTagEditor(key: key, value: key.flatMap { properties[$0] }) { [weak self] key, value in
            guard let self else { return }
            var updated = self.properties
            updated[key] = value
            self.apply(updated)
        }
    }

    func numberOfSections(in _: UITableView) -> Int { sections.count }

    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].name }

    func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        guard section == 0 else { return nil }
        if isDeleted { return "Undo deletion to edit this object." }
        if properties.isEmpty { return "Choose a preset or add a tag to describe this object." }
        return "Edits are saved on this device until you publish."
    }

    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let data = sections[indexPath.section].items[indexPath.row]
        if case .key = data {
            let cell = tableView.dequeueReusableCell(withIdentifier: "tag", for: indexPath) as! KeyValueEditCell
            cell.configure(data: data)
            cell.selectionStyle = isDeleted ? .none : .default
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "preset", for: indexPath) as! SimpleCell
        cell.configureForEditObject(data: data)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isDeleted else { return }
        switch sections[indexPath.section].items[indexPath.row] {
        case let .key(key, _):
            editTag(key: key)
        case let .item(path):
            guard let item = PresetClient().getItemFromPath(path: path) else { return }
            let nav = CategoryNavigationController(rootViewController: ItemTagsViewController(item: item))
            nav.objectProperties = properties
            nav.callbackClosure = { [weak self] in self?.apply($0) }
            present(nav, animated: true)
        default:
            break
        }
    }

    func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard !isDeleted, case let .key(key, _) = sections[indexPath.section].items[indexPath.row] else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            guard let self else { done(false); return }
            var updated = self.properties
            updated.removeValue(forKey: key)
            self.apply(updated)
            done(self.properties[key] == nil)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
}
