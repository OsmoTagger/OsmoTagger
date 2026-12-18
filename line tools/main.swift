import Foundation

do {
    let catalog = try PresetCatalog.bundled()
    let unresolved = Set(catalog.itemPaths.values).subtracting(catalog.items.keys)
    print("\(catalog.categories.count) categories, \(catalog.items.count) presets, \(catalog.chunks.count) chunks")
    if !unresolved.isEmpty {
        for path in unresolved.sorted() {
            print("Unknown preset", path.category, path.group ?? "", path.item)
        }
        exit(EXIT_FAILURE)
    }
} catch {
    FileHandle.standardError.write(Data("Could not read defaultPresets.xml. \(error)\n".utf8))
    exit(EXIT_FAILURE)
}
