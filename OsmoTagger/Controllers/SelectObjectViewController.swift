import UIKit

final class SelectObjectViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource {
    var objects: [OSMAnyObject]
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    init(objects: [OSMAnyObject]) {
        self.objects = objects
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "object")
        NotificationCenter.default.addObserver(self, selector: #selector(fillData), name: .presetsLoaded, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setToolbarHidden(true, animated: animated)
        fillData()
    }

    @objc func fillData() {
        let drafts = AppSettings.settings.drafts.changes
        objects.removeAll { $0.id < 0 && drafts[$0.objectID] == nil }
        objects.sort { ($0.type, $0.id) < ($1.type, $1.id) }
        title = "\(objects.count) object\(objects.count == 1 ? "" : "s")"
        tableView.reloadData()
    }

    private func currentObject(at row: Int) -> OSMAnyObject {
        var original = objects[row]
        if let draft = AppSettings.settings.drafts.changes[original.objectID] { return draft.object }
        // A draft outside the downloaded area may have been discarded in the editor.
        if original.properties != original.oldTags {
            original.tag = original.oldTags.map { Tag(k: $0.key, v: $0.value) }
        }
        return original
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { objects.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "object", for: indexPath)
        cell.contentConfiguration = currentObject(at: indexPath.row).listContent()
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_: UITableView, didSelectRowAt indexPath: IndexPath) {
        let editor = EditObjectViewController(object: currentObject(at: indexPath.row))
        navigationController?.pushViewController(editor, animated: true)
    }
}
