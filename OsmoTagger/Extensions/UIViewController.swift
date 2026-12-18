//
//  UIViewController.swift
//  OSM editor
//
//  Created by Arkadiy on 29.01.2023.
//

import Foundation
import UIKit

extension UIViewController {
    func presentTagEditor(key: String?, value: String?, save: @escaping (String, String) -> Void) {
        let dialog = UIAlertController(title: key ?? "Add tag", message: key == nil ? "Tag keys are case-sensitive." : nil, preferredStyle: .alert)
        let apply = UIAlertAction(title: "Save", style: .default) { [weak dialog] _ in
            guard let fields = dialog?.textFields,
                  let name = key ?? fields.first?.text, let text = fields.last?.text else { return }
            save(name.trimmingCharacters(in: .whitespacesAndNewlines), text)
        }
        let validate = { [weak dialog, weak apply] in
            apply?.isEnabled = dialog?.textFields?.allSatisfy {
                !($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            } == true
        }
        func addField(_ placeholder: String, _ text: String?) {
            dialog.addTextField { field in
                field.placeholder = placeholder
                field.accessibilityLabel = placeholder
                field.autocapitalizationType = .none
                field.autocorrectionType = .no
                field.smartDashesType = .no
                field.smartQuotesType = .no
                field.text = text
                field.addAction(UIAction { _ in validate() }, for: .editingChanged)
            }
        }
        if key == nil { addField("Key", nil) }
        addField("Value", value)
        dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        dialog.addAction(apply)
        dialog.preferredAction = apply
        validate()
        present(dialog, animated: true)
    }

    //  Method for presenting UIAlertController on any ViewController.
    func showAction(message: String, addAlerts: [UIAlertAction]) {
        DispatchQueue.main.async {
            let alert = UIAlertController(title: "", message: message, preferredStyle: .alert)
            if addAlerts.isEmpty {
                alert.addAction(UIAlertAction(title: "Ok", style: .default))
            } else {
                for action in addAlerts {
                    alert.addAction(action)
                }
            }
            self.present(alert, animated: true, completion: nil)
        }
    }
}
