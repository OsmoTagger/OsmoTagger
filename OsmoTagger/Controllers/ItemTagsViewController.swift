import SafariServices
import UIKit

final class ItemTagsViewController: SheetViewController, UITableViewDataSource, UITableViewDelegate {
    private let item: Item
    private var elements: [ItemElements] = []
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var catalog: CategoryNavigationController? { navigationController as? CategoryNavigationController }

    init(item: Item) {
        self.item = item
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = item.name
        navigationItem.backButtonDisplayMode = .minimal
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(ItemCell.self, forCellReuseIdentifier: "field")
        var links: [ItemElements] = []
        func expand(_ entries: [ItemElements], visiting: Set<String>) {
            for entry in entries {
                switch entry {
                case let .reference(id):
                    guard !visiting.contains(id), let chunk = AppSettings.settings.chunks[id] else { continue }
                    expand(chunk, visiting: visiting.union([id]))
                case .presetLink:
                    links.append(entry)
                default:
                    elements.append(entry)
                }
            }
        }
        expand(item.elements, visiting: [])
        if !links.isEmpty { elements += [.label(text: "Related presets")] + links }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    private func set(_ value: String?, for key: String) {
        catalog?.objectProperties[key] = value
        tableView.reloadData()
    }

    private func edit(_ key: String) {
        presentTagEditor(key: key, value: catalog?.objectProperties[key]) { [weak self] key, value in
            self?.set(value, for: key)
        }
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { elements.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "field", for: indexPath) as! ItemCell
        let tags = catalog?.objectProperties ?? [:]
        switch elements[indexPath.row] {
        case let .key(key, value):
            cell.configure(title: key, value: value, checked: tags[key] == value)
        case .link:
            cell.configure(title: "Open wiki", symbol: "book", link: true)
        case let .text(text, key):
            cell.configure(title: text, value: tags[key] ?? key, symbol: "pencil")
        case let .combo(key, values, _):
            var options = values.map { value in
                UIAction(title: value, state: tags[key] == value ? .on : .off) { [weak self] _ in
                    self?.set(value, for: key)
                }
            }
            options.append(UIAction(title: "Custom value", image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.edit(key)
            })
            cell.configure(title: key, value: tags[key] ?? "Choose a value", menu: UIMenu(children: options))
        case let .multiselect(key, _, text):
            cell.configure(title: text, value: tags[key]?.replacingOccurrences(of: ";", with: ", ") ?? key, link: true)
        case let .check(key, text, value):
            cell.configure(title: text ?? key, value: tags[key] ?? key, checked: tags[key] == (value ?? "yes"))
        case let .label(text):
            cell.configure(title: text)
        case let .presetLink(name):
            cell.configure(title: name, symbol: "tag", link: true)
        case .reference, .item:
            cell.configure(title: "Unavailable")
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let catalog else { return }
        switch elements[indexPath.row] {
        case let .link(wiki):
            guard let url = URL(string: "https://wiki.openstreetmap.org/wiki/" + wiki) else { return }
            present(SFSafariViewController(url: url), animated: true)
        case let .presetLink(name):
            guard let related = PresetClient().getItemFromName(name: name) else { return }
            catalog.pushViewController(ItemTagsViewController(item: related), animated: true)
        case let .multiselect(key, values, _):
            let controller = MultiSelectViewController(values: values, key: key, inputValue: catalog.objectProperties[key])
            controller.callbackClosure = { [weak self] in self?.set($0, for: key) }
            catalog.pushViewController(controller, animated: true)
        case let .text(_, key), let .combo(key, _, _):
            edit(key)
        case let .key(key, value):
            set(catalog.objectProperties[key] == value ? nil : value, for: key)
        case let .check(key, _, value):
            let yes = value ?? "yes"
            set(catalog.objectProperties[key] == yes ? nil : yes, for: key)
        default:
            break
        }
    }

    func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let key: String
        switch elements[indexPath.row] {
        case let .key(k, _), let .check(k, _, _), let .combo(k, _, _), let .multiselect(k, _, _), let .text(_, k):
            key = k
        default:
            return nil
        }
        guard catalog?.objectProperties[key] != nil else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            self?.set(nil, for: key)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
}
