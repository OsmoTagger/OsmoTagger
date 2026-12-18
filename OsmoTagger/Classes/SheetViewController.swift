import UIKit

class SheetViewController: UIViewController {
    private lazy var closeButton = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSheet))

    var rightButtons: [UIBarButtonItem] = [] {
        didSet { navigationItem.rightBarButtonItems = [closeButton] + rightButtons }
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        navigationItem.rightBarButtonItems = [closeButton]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError() }

    @objc func closeSheet() {
        if let sheet = navigationController as? SheetNavigationController, let close = sheet.tapCloseClosure {
            close()
        } else {
            navigationController?.dismiss(animated: true)
        }
    }

    func setupList(_ table: UITableView, bottom: NSLayoutYAxisAnchor? = nil) {
        view.backgroundColor = table.backgroundColor
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 58
        table.keyboardDismissMode = .onDrag
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: bottom ?? view.keyboardLayoutGuide.topAnchor, constant: bottom == nil ? 0 : -8),
        ])
    }
}
