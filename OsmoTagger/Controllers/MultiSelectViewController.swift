import UIKit

final class MultiSelectViewController: SheetViewController, UITableViewDelegate, UITableViewDataSource {
    private let values: [String]
    private var selection: TagValues
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    var callbackClosure: ((String?) -> Void)?

    init(values: [String], key: String, inputValue: String?) {
        self.values = values
        selection = TagValues(inputValue)
        super.init()
        title = key
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupList(tableView)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(SelectValuesCell.self, forCellReuseIdentifier: "value")
    }

    func tableView(_: UITableView, numberOfRowsInSection _: Int) -> Int { values.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "value", for: indexPath) as! SelectValuesCell
        let value = values[indexPath.row]
        cell.configure(value, checked: selection.values.contains(value))
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        selection.toggle(values[indexPath.row])
        callbackClosure?(selection.rawValue)
        tableView.deselectRow(at: indexPath, animated: false)
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}
