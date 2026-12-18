//
//  Presets.swift
//  OsmoTagger
//
//  Created by Аркадий Торвальдс on 25.08.2023.
//

import Foundation

// Class for searching presets.
@MainActor
final class PresetClient {
    private var catalog: PresetCatalog? { AppSettings.settings.catalog }

    func getItemFromPath(path: ItemPath) -> Item? {
        catalog?.items[path]
    }

    func getItemFromName(name: String) -> Item? {
        guard let catalog, let path = catalog.names[name] else { return nil }
        return catalog.items[path]
    }

    func getItemsFromTags(properties: [String: String]) -> [ItemPath] {
        guard let paths = catalog?.itemPaths else { return [] }
        if let exact = paths[properties] { return [exact] }
        // Prefer specific presets. Dictionary iteration order changes between launches.
        return paths.compactMap { keys, path -> (Int, ItemPath)? in
            guard keys.allSatisfy({ properties[$0.key] == $0.value }) else { return nil }
            return (keys.count, path)
        }
        .sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
        .map { $0.1 }
    }
}
