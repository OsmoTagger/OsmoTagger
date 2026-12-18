//
//  ScreenManager.swift
//  OsmoTagger
//
//  Created by Аркадий Торвальдс on 22.09.2023.
//

import UIKit

@MainActor
final class ScreenManager {
    private(set) var navController: SheetNavigationController?

    var moveUpClosure: EmptyBlock?
    var moveLeftClosure: ((UIView) -> Void)?
    var moveRightClosure: EmptyBlock?
    var moveDownClosure: EmptyBlock?
    var removeTappedObjectsClosure: EmptyBlock?

    private let minimumSidebarWidth: CGFloat = 320
    private let preferredSidebarWidth: CGFloat = 400

    // MARK: CHANGESET

    func openSavedNodesVC(parent: UIViewController) {
        let savedNodesVC = SavedNodesViewController(store: AppSettings.settings.drafts)
        savedNodesVC.delegate = parent as? UpdateSourceDataProtocol
        openViewController(parent: parent, newVC: savedNodesVC, expanded: true)
    }

    // MARK: SETTINGS

    func openSettings(parent: UIViewController) {
        let vc = SettingsViewController()
        openViewController(parent: parent, newVC: vc, expanded: true)
    }

    func openSelectObjectVC(parent: UIViewController, objects: [OSMAnyObject]) {
        if let select = navController?.viewControllers.first as? SelectObjectViewController {
            select.objects = objects
            select.fillData()
            navController?.popToRootViewController(animated: true)
        } else {
            openViewController(parent: parent, newVC: SelectObjectViewController(objects: objects))
        }
    }

    func editObject(parent: UIViewController, object: OSMAnyObject) {
        let current = AppSettings.settings.drafts.changes[object.objectID]?.object ?? object
        if let editor = navController?.viewControllers.first as? EditObjectViewController {
            editor.updateViewController(newObject: current)
        } else {
            openViewController(parent: parent, newVC: EditObjectViewController(object: current))
        }
    }

    private func openViewController(parent: UIViewController, newVC: UIViewController, expanded: Bool = false) {
        if let nav = navController {
            if nav.viewControllers.first is SelectObjectViewController {
                removeTappedObjectsClosure?()
            }
            nav.setViewControllers([newVC], animated: true)
            if expanded, let sheet = nav.sheetPresentationController {
                sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
            }
            return
        }
        navController = SheetNavigationController(rootViewController: newVC)
        if parent.traitCollection.userInterfaceIdiom == .pad && parent.view.bounds.width >= minimumSidebarWidth + 320 {
            slideViewController(parent: parent)
        } else {
            if expanded { navController?.sheetPresentationController?.selectedDetentIdentifier = .large }
            presentViewController(parent: parent)
        }
    }

    private func clearSelection() {
        AppSettings.settings.editableObject = nil
        removeTappedObjectsClosure?()
    }

    private func presentViewController(parent: UIViewController) {
        guard let navVC = navController else { return }
        navVC.dismissClosure = { [weak self] in
            guard let self else { return }
            self.clearSelection()
            self.moveDownClosure?()
            self.navController = nil
        }
        moveUpClosure?()
        parent.present(navVC, animated: true)
    }

    private func slideViewController(parent: UIViewController) {
        guard let navVC = navController else { return }
        let childAnchor = navVC.view.trailingAnchor.constraint(equalTo: parent.view.trailingAnchor, constant: preferredSidebarWidth)
        let preferredWidth = navVC.view.widthAnchor.constraint(equalToConstant: preferredSidebarWidth)
        preferredWidth.priority = UILayoutPriority(800)
        let minimumWidth = navVC.view.widthAnchor.constraint(greaterThanOrEqualToConstant: minimumSidebarWidth)
        minimumWidth.priority = UILayoutPriority(999)
        navVC.view.translatesAutoresizingMaskIntoConstraints = false
        navVC.tapCloseClosure = { [weak navVC, weak self, weak childAnchor, weak parent] in
            guard navVC?.view.isUserInteractionEnabled == true else { return }
            navVC?.view.isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.2, animations: { [weak self, weak childAnchor, weak parent] in
                guard let self = self,
                      let childAnchor = childAnchor,
                      let parent = parent else { return }
                self.clearSelection()
                self.moveRightClosure?()
                childAnchor.constant = self.preferredSidebarWidth
                parent.view.layoutIfNeeded()
            }, completion: { [weak self, weak navVC] _ in
                navVC?.willMove(toParent: nil)
                navVC?.view.removeFromSuperview()
                navVC?.removeFromParent()
                self?.navController = nil
            })
        }
        parent.addChild(navVC)
        parent.view.addSubview(navVC.view)
        NSLayoutConstraint.activate([
            navVC.view.topAnchor.constraint(equalTo: parent.view.topAnchor),
            childAnchor,
            preferredWidth, minimumWidth,
            navVC.view.widthAnchor.constraint(lessThanOrEqualTo: parent.view.widthAnchor),
            navVC.view.bottomAnchor.constraint(equalTo: parent.view.bottomAnchor),
        ])
        navVC.didMove(toParent: parent)
        parent.view.layoutIfNeeded()
        UIView.animate(withDuration: 0.2, animations: { [weak self, weak childAnchor] in
            guard let self else { return }
            self.moveLeftClosure?(navVC.view)
            childAnchor?.constant = 0
            parent.view.layoutIfNeeded()
        })
    }
}

