//
//  UIViewController.swift
//  OSM editor
//
//  Created by Arkadiy on 29.01.2023.
//

import Foundation
import UIKit

extension UIViewController {
    func confirmReplacements(_ changes: [TagChange], title: String, apply: @escaping () -> Void) {
        let replacements = changes.compactMap { change -> String? in
            guard let before = change.before, let after = change.after, before != after else { return nil }
            return "\(change.key)  \(before) → \(after)"
        }
        guard !replacements.isEmpty else { apply(); return }
        let alert = UIAlertController(title: title, message: replacements.joined(separator: "\n"), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Replace", style: .destructive) { _ in apply() })
        present(alert, animated: true)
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
