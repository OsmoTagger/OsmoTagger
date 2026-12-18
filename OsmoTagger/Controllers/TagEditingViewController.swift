import SwiftUI
import UIKit

class TagEditingViewController: SheetViewController {
    let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private(set) var session: TagEditSession
    private var input: (path: IndexPath, cell: TagInputCell)?
    var isAdding: Bool { input?.cell.isNew == true }
    var isEditingTag: Bool { input != nil }
    private var lastTableHeight: CGFloat = 0

    init(session: TagEditSession) {
        self.session = session
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupList(tableView)
    }

    func replaceSession(_ next: TagEditSession) {
        session.didChange = nil
        session = next
    }

    func refreshTags() {
        tableView.reloadData()
    }

    func inputCell(at path: IndexPath) -> TagInputCell? {
        input?.path == path ? input?.cell : nil
    }

    func beginInput(at path: IndexPath, key: String?, title: String? = nil, choices: [String] = []) {
        if let cell = inputCell(at: path) { cell.focus(); return }
        guard finishInput() else { return }
        if key == WeeklyHours.key {
            editOpeningHours(value: session.tags[WeeklyHours.key] ?? "", examples: choices)
            return
        }
        let cell = TagInputCell(key: key, title: title, tags: session.tags, choices: choices)
        cell.onEditHours = { [weak self, weak cell] in
            guard let self, let cell, self.session.tags[WeeklyHours.key] == nil else { return }
            self.editOpeningHours(value: cell.value, examples: [])
        }
        cell.onFinish = { [weak self] save in self?.finishInput(save: save) }
        cell.onResize = { [weak self] in
            guard let self, self.input != nil else { return }
            self.tableView.performBatchUpdates(nil)
        }
        input = (path, cell)
        if let sheet = navigationController?.sheetPresentationController {
            sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
        }
        tableView.reloadData()
        tableView.layoutIfNeeded()
        tableView.scrollToRow(at: path, at: .middle, animated: false)
        tableView.layoutIfNeeded()
        cell.focus()
    }

    private func editOpeningHours(value: String, examples: [String]) {
        guard presentedViewController == nil else { return }
        view.endEditing(true)
        let options = examples.isEmpty ? AppSettings.settings.catalog?.index.suggestValues("", for: WeeklyHours.key) ?? [] : examples
        let previous = session.tags[WeeklyHours.key]
        let editor = OpeningHoursEditor(value: value, isNew: previous == nil, examples: options) { [weak self, session] value in
            guard let self, self.session === session, session.tags[WeeklyHours.key] == previous else {
                throw DraftStore.StoreError.outdated
            }
            try session.set(value, for: WeeklyHours.key)
            if self.isAdding { self.finishInput(save: false) }
            else { self.refreshTags() }
        }
        let sheet = UIHostingController(rootView: editor)
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        present(sheet, animated: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard lastTableHeight != tableView.bounds.height else { return }
        lastTableHeight = tableView.bounds.height
        if let input, input.cell.window != nil {
            tableView.scrollRectToVisible(tableView.rectForRow(at: input.path), animated: false)
        }
    }

    @discardableResult
    func finishInput(save: Bool = true) -> Bool {
        guard let current = input else { return true }
        let cell = current.cell
        if save && cell.isDirty && !cell.canSave {
            cell.validate(showMissing: true)
            cell.focus()
            return false
        }
        input = nil
        if save && cell.isDirty {
            do {
                try session.set(cell.value, for: cell.key)
            } catch {
                input = current
                showAction(message: error.localizedDescription, addAlerts: [])
                return false
            }
        }
        cell.endEditing(true)
        refreshTags()
        return true
    }

    override func closeSheet() {
        guard finishInput() else { return }
        super.closeSheet()
    }

    override func viewWillDisappear(_ animated: Bool) {
        if let input, !(presentedViewController is UIHostingController<OpeningHoursEditor>) {
            finishInput(save: input.cell.canSave)
        }
        super.viewWillDisappear(animated)
    }

    @discardableResult
    func performEdit(_ change: () throws -> Void) -> Bool {
        guard finishInput() else { return false }
        do {
            try change()
            refreshTags()
            return true
        } catch {
            showAction(message: error.localizedDescription, addAlerts: [])
            return false
        }
    }

    var historyButtons: [UIBarButtonItem] {
        let undo = UIBarButtonItem(image: UIImage(systemName: "arrow.uturn.backward"), style: .plain, target: self, action: #selector(undoEdit))
        undo.accessibilityLabel = "Undo tag edit"
        undo.isEnabled = session.canUndo
        let redo = UIBarButtonItem(image: UIImage(systemName: "arrow.uturn.forward"), style: .plain, target: self, action: #selector(redoEdit))
        redo.accessibilityLabel = "Redo tag edit"
        redo.isEnabled = session.canRedo
        return [undo, redo]
    }

    @objc private func undoEdit() { performEdit { try session.undo() } }
    @objc private func redoEdit() { performEdit { try session.redo() } }
}
