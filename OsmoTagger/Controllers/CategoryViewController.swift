import UIKit

final class CategoryViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating {
    private let search = UISearchController(searchResultsController: nil)
    private let categoryName: String?
    private let groupName: String?
    private let session: TagEditSession
    private let recents: RecentPresets
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var entries: [CategoryTableData] = []
    private var recent: [CategoryTableData] = []
    private var results: [CategoryTableData]?
    private var activePreset: ItemPath?
    private var hasRecent: Bool { results == nil && !recent.isEmpty }

    init(session: TagEditSession, categoryName: String? = nil, groupName: String? = nil, recents: RecentPresets = RecentPresets()) {
        self.session = session
        self.categoryName = categoryName
        self.groupName = groupName
        self.recents = recents
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = groupName ?? categoryName ?? "Presets"
        navigationItem.backButtonDisplayMode = .minimal
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search by name or tag"
        search.searchBar.autocapitalizationType = .none
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(CategoryCell.self, forCellReuseIdentifier: "entry")
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .presetsLoaded, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        reload()
    }

    private func entry(_ item: Item) -> CategoryTableData {
        CategoryTableData(type: .item(PresetTags(item.elements)), icon: item.icon, text: item.name, path: item.path)
    }

    @objc private func reload() {
        activePreset = PresetClient().getItemsFromTags(properties: session.tags).first
        let categories = AppSettings.settings.categories
        let type = session.object.type
        entries = []
        recent = []
        if let categoryName, let category = categories.first(where: { $0.name == categoryName }) {
            if let groupName {
                let items = category.group.first { $0.name == groupName }?.item ?? []
                entries = items.filter { $0.type.contains(type) }.map(entry)
            } else {
                for group in category.group where group.item.contains(where: { $0.type.contains(type) }) {
                    entries.append(CategoryTableData(type: .group, icon: group.icon, text: group.name))
                }
                entries += category.item.filter { $0.type.contains(type) }.map(entry)
            }
        } else if let catalog = AppSettings.settings.catalog {
            recent = recents.items(in: catalog, for: type).map(entry)
            entries = categories.filter { category in
                category.item.contains { $0.type.contains(type) } ||
                    category.group.contains { $0.item.contains { $0.type.contains(type) } }
            }.map { CategoryTableData(type: .category, icon: $0.icon, text: $0.name) }
        }
        updateSearchResults(for: search)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty, let catalog = AppSettings.settings.catalog {
            results = catalog.search(query, for: session.object.type).map { item, tags in
                CategoryTableData(type: .item(tags), icon: item.icon, text: item.name, path: item.path)
            }
        } else {
            results = nil
        }
        if (results ?? entries).isEmpty {
            let message = UILabel()
            message.textAlignment = .center
            message.textColor = .secondaryLabel
            message.font = .preferredFont(forTextStyle: .body)
            message.adjustsFontForContentSizeCategory = true
            message.numberOfLines = 0
            if AppSettings.settings.presetLoadingFailed {
                message.text = "Could not load presets.\nUse Add tag in the editor."
            } else {
                message.text = AppSettings.settings.categories.isEmpty ? "Loading presets…" : "No matching presets"
            }
            tableView.backgroundView = message
        } else {
            tableView.backgroundView = nil
        }
        tableView.reloadData()
    }

    private func rows(in section: Int) -> [CategoryTableData] {
        if let results { return results }
        return hasRecent && section == 0 ? recent : entries
    }

    func numberOfSections(in _: UITableView) -> Int { hasRecent ? 2 : 1 }

    func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard hasRecent else { return nil }
        return section == 0 ? "Recent" : "Categories"
    }

    func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int { rows(in: section).count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "entry", for: indexPath) as! CategoryCell
        let data = rows(in: indexPath.section)[indexPath.row]
        cell.configure(data, showPath: results != nil || (hasRecent && indexPath.section == 0), active: activePreset)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let data = rows(in: indexPath.section)[indexPath.row]
        switch data.type {
        case .category, .group:
            let next = CategoryViewController(session: session, categoryName: categoryName ?? data.text,
                                              groupName: categoryName == nil ? nil : data.text, recents: recents)
            navigationController?.pushViewController(next, animated: true)
        case .item(let preset):
            guard let path = data.path, let item = PresetClient().getItemFromPath(path: path) else { return }
            let updated = preset.applying(to: session.tags)
            if updated == session.tags {
                recents.record(path)
                navigationController?.pushViewController(ItemTagsViewController(item: item, session: session), animated: true)
                return
            }
            confirmReplacements(TagChange.compare(session.tags, with: updated), title: "Apply \(item.name)?") { [weak self] in
                self?.apply(updated, path: path)
            }
        }
    }

    private func apply(_ tags: [String: String], path: ItemPath) {
        do {
            try session.apply(tags)
            recents.record(path)
            navigationController?.presentingViewController?.dismiss(animated: true)
        } catch {
            showAction(message: error.localizedDescription, addAlerts: [])
        }
    }
}
