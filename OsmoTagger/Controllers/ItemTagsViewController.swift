import SafariServices
import UIKit

final class ItemTagsViewController: TagEditingViewController, UITableViewDataSource, UITableViewDelegate {
    private let item: Item
    private var elements: [ItemElements] = []
    init(item: Item, session: TagEditSession) {
        self.item = item
        super.init(session: session)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = item.name
        navigationItem.backButtonDisplayMode = .minimal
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
        navigationController?.setToolbarHidden(false, animated: animated)
        refreshTags()
    }

    override func refreshTags() {
        let done = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(closeSheet))
        toolbarItems = historyButtons + [UIBarButtonItem(systemItem: .flexibleSpace), done]
        super.refreshTags()
    }

    @discardableResult
    private func set(_ value: String?, for key: String) -> Bool {
        performEdit { try session.set(value, for: key) }
    }

    private func toggle(_ value: String, for key: String) {
        let current = session.tags[key]
        let next = current == value ? nil : value
        let change = TagChange(key: key, before: current, after: next)
        confirmReplacements([change], title: "Replace \(key)?") { [weak self] in
            self?.set(next, for: key)
        }
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { elements.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if let cell = inputCell(at: indexPath) { return cell }
        let cell = tableView.dequeueReusableCell(withIdentifier: "field", for: indexPath) as! ItemCell
        let tags = session.tags
        switch elements[indexPath.row] {
        case let .key(key, value):
            cell.configure(title: key, value: value, checked: tags[key] == value)
        case .link:
            cell.configure(title: "Open wiki", symbol: "book", link: true)
        case let .text(text, key):
            cell.configure(title: text, value: tags[key] ?? key, symbol: "pencil")
        case let .combo(key, text, values, _):
            if key == WeeklyHours.key {
                cell.configure(title: text, value: tags[key] ?? "Set opening hours", symbol: "clock", link: true)
                break
            }
            var options = values.map { value in
                UIAction(title: value, state: tags[key] == value ? .on : .off) { [weak self] _ in
                    self?.set(value, for: key)
                }
            }
            options.append(UIAction(title: "Custom value", image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.beginInput(at: indexPath, key: key, title: text, choices: values)
            })
            cell.configure(title: text, value: tags[key] ?? key, menu: UIMenu(children: options))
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
        if let cell = inputCell(at: indexPath) { cell.focus(); return }
        guard finishInput() else { return }
        switch elements[indexPath.row] {
        case let .link(wiki):
            guard let url = URL(string: "https://wiki.openstreetmap.org/wiki/" + wiki) else { return }
            present(SFSafariViewController(url: url), animated: true)
        case let .presetLink(name):
            guard let related = PresetClient().getItemFromName(name: name) else { return }
            if let path = related.path { RecentPresets().record(path) }
            navigationController?.pushViewController(ItemTagsViewController(item: related, session: session), animated: true)
        case let .multiselect(key, values, _):
            let controller = MultiSelectViewController(values: values, key: key, inputValue: session.tags[key])
            controller.callbackClosure = { [weak self] in self?.set($0, for: key) }
            navigationController?.pushViewController(controller, animated: true)
        case let .text(text, key):
            beginInput(at: indexPath, key: key, title: text)
        case let .combo(key, text, values, _):
            beginInput(at: indexPath, key: key, title: text, choices: values)
        case let .key(key, value):
            toggle(value, for: key)
        case let .check(key, _, value):
            toggle(value ?? "yes", for: key)
        default:
            break
        }
    }

    func tableView(_: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let key: String
        switch elements[indexPath.row] {
        case let .key(k, _), let .check(k, _, _), let .combo(k, _, _, _), let .multiselect(k, _, _), let .text(_, k):
            key = k
        default:
            return nil
        }
        guard !isEditingTag, session.tags[key] != nil else { return nil }
        let remove = UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            done(self?.set(nil, for: key) ?? false)
        }
        return UISwipeActionsConfiguration(actions: [remove])
    }
}
