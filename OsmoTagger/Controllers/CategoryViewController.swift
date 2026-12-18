import UIKit

final class CategoryViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource, UISearchResultsUpdating {
    private let search = UISearchController(searchResultsController: nil)
    private let categoryName: String?
    private let groupName: String?
    private let activePreset: ItemPath?
    private let elementType: OSMObjectType
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var entries: [CategoryTableData] = []
    private var results: [CategoryTableData]?
    private var rows: [CategoryTableData] { results ?? entries }

    init(categoryName: String?, groupName: String?, lastPreset: ItemPath?, elementType: OSMObjectType) {
        self.categoryName = categoryName
        self.groupName = groupName
        activePreset = lastPreset
        self.elementType = elementType
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = groupName ?? categoryName ?? "Presets"
        navigationItem.backButtonDisplayMode = .minimal
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.placeholder = "Search all presets"
        navigationItem.searchController = search
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(CategoryCell.self, forCellReuseIdentifier: "entry")
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .presetsLoaded, object: nil)
        reload()
    }

    private func entry(_ item: Item) -> CategoryTableData {
        var tags: [String: String] = [:]
        for element in item.elements {
            switch element {
            case let .key(key, value), let .combo(key, _, .some(value)): tags[key] = value
            default: break
            }
        }
        return CategoryTableData(type: .item(tags: tags), icon: item.icon, text: item.name, path: item.path)
    }

    @objc private func reload() {
        let categories = AppSettings.settings.categories
        entries = []
        if let categoryName, let category = categories.first(where: { $0.name == categoryName }) {
            if let groupName {
                let items = category.group.first { $0.name == groupName }?.item ?? []
                entries = items.filter { $0.type.contains(elementType) }.map(entry)
            } else {
                for group in category.group where group.item.contains(where: { $0.type.contains(elementType) }) {
                    entries.append(CategoryTableData(type: .group, icon: group.icon, text: group.name))
                }
                entries += category.item.filter { $0.type.contains(elementType) }.map(entry)
            }
        } else {
            entries = categories.map { CategoryTableData(type: .category, icon: $0.icon, text: $0.name) }
        }
        updateSearchResults(for: search)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let query = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            results = nil
        } else {
            var matches: [CategoryTableData] = []
            for category in AppSettings.settings.categories {
                func append(_ items: [Item]) {
                    for item in items where item.type.contains(elementType) && item.name.localizedStandardContains(query) {
                        matches.append(entry(item))
                    }
                }
                append(category.item)
                for group in category.group { append(group.item) }
            }
            results = matches
        }
        if rows.isEmpty {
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

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "entry", for: indexPath) as! CategoryCell
        cell.configure(rows[indexPath.row], showPath: results != nil, active: activePreset)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let nav = navigationController as? CategoryNavigationController else { return }
        let data = rows[indexPath.row]
        switch data.type {
        case .category, .group:
            let next = CategoryViewController(categoryName: categoryName ?? data.text,
                                              groupName: categoryName == nil ? nil : data.text,
                                              lastPreset: activePreset, elementType: elementType)
            nav.pushViewController(next, animated: true)
        case .item(let tags):
            if !tags.isEmpty {
                nav.objectProperties.merge(tags) { _, value in value }
                nav.dismiss(animated: true)
            } else if let path = data.path, let item = PresetClient().getItemFromPath(path: path) {
                nav.pushViewController(ItemTagsViewController(item: item), animated: true)
            } else {
                showAction(message: "This preset is unavailable.", addAlerts: [])
            }
        }
    }
}
