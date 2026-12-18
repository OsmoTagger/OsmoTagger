import Foundation

struct TagChange: Equatable {
    let key: String
    let before: String?
    let after: String?

    static func compare(_ original: [String: String], with updated: [String: String]) -> [TagChange] {
        Set(original.keys).union(updated.keys).sorted().compactMap { key in
            guard original[key] != updated[key] else { return nil }
            return TagChange(key: key, before: original[key], after: updated[key])
        }
    }
}

extension Draft {
    var tagChanges: [TagChange] {
        TagChange.compare(object.id < 0 ? [:] : object.oldTags, with: isDeletion ? [:] : object.properties)
    }
}

// One editor and its preset sheets share the same history. A successful write
// is the boundary of an undo step, including presets that change several tags.
@MainActor
final class TagEditSession {
    let object: OSMAnyObject
    let store: DraftStore
    private(set) var tags: [String: String]
    private var past: [[String: String]] = []
    private var future: [[String: String]] = []
    var didChange: (() -> Void)?

    init(object: OSMAnyObject, store: DraftStore) {
        self.object = object
        self.store = store
        tags = object.properties
    }

    var draft: Draft? { store.changes[object.objectID] }
    var isDeleted: Bool { draft?.isDeletion == true }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    func set(_ value: String?, for key: String) throws {
        var updated = tags
        updated[key] = value
        try apply(updated)
    }

    func apply(_ updated: [String: String]) throws {
        guard tags != updated else { return }
        try save(updated)
        past.append(tags)
        if past.count > 50 { past.removeFirst() }
        future.removeAll()
        tags = updated
        didChange?()
    }

    func undo() throws {
        guard let previous = past.last else { return }
        try save(previous)
        future.append(tags)
        tags = past.removeLast()
        didChange?()
    }

    func redo() throws {
        guard let next = future.last else { return }
        try save(next)
        past.append(tags)
        tags = future.removeLast()
        didChange?()
    }

    private func save(_ updated: [String: String]) throws {
        guard !isDeleted else { throw DraftStore.StoreError.outdated }
        try store.save(object, properties: updated)
    }

    func discard() throws {
        try store.discard(object.objectID)
        tags = object.id < 0 ? [:] : object.oldTags
        past.removeAll()
        future.removeAll()
        didChange?()
    }
}
