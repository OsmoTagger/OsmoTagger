import Foundation

struct Draft: Codable, Equatable {
    let object: OSMAnyObject
    let isDeletion: Bool

    enum Action: String, CaseIterable {
        case create = "Created"
        case edit = "Edited"
        case delete = "Deleted"
    }

    var action: Action {
        isDeletion ? .delete : (object.id < 0 ? .create : .edit)
    }
}

struct Publication {
    let drafts: [Draft]
    let comment: String

    init(drafts: [Draft], comment: String) {
        self.drafts = drafts
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        self.comment = text.isEmpty ? Self.summary(for: drafts) : text
    }

    static func summary(for drafts: [Draft]) -> String {
        Draft.Action.allCases.compactMap { action in
            let count = drafts.filter { $0.action == action }.count
            guard count > 0 else { return nil }
            return "\(count) \(action.rawValue.lowercased())"
        }.joined(separator: ", ")
    }

    func changeset() throws -> osmChange {
        try osmChange(sendObjs: drafts.filter { !$0.isDeletion }.map(\.object),
                      deleteObjs: drafts.filter(\.isDeletion).map(\.object))
    }
}

// One file keeps a transition from editing to deleting atomic. Legacy files
// stay untouched and are read only until the first successful write.
@MainActor
final class DraftStore {
    private let file: URL
    private(set) var changes: [OSMObjectID: Draft] = [:]
    private(set) var readError: Error?
    private(set) var isPublishing = false
    var onChange: (() -> Void)?

    init(directory: URL) {
        file = directory.appendingPathComponent("pendingChanges.json")
        do {
            let drafts: [Draft]
            if FileManager.default.fileExists(atPath: file.path) {
                drafts = try JSONDecoder().decode([Draft].self, from: Data(contentsOf: file))
            } else {
                drafts = try ["savedNodes.data", "deletedNodes.data"].flatMap { name -> [Draft] in
                    let url = directory.appendingPathComponent(name)
                    guard FileManager.default.fileExists(atPath: url.path) else { return [] }
                    let legacy = try JSONDecoder().decode([Int: OSMAnyObject].self, from: Data(contentsOf: url))
                    return legacy.values.map { Draft(object: $0, isDeletion: name == "deletedNodes.data") }
                }
            }
            changes = try Dictionary(drafts.map { ($0.object.objectID, $0) }, uniquingKeysWith: { _, _ in
                throw StoreError.conflict
            })
        } catch {
            // Never replace an unreadable draft file with an empty collection.
            readError = error
        }
    }

    enum StoreError: LocalizedError {
        case conflict, publishing, outdated, cleanup
        var errorDescription: String? {
            switch self {
            case .conflict: return "Conflicting drafts were found. The original files have been preserved."
            case .publishing: return "A publication is already in progress."
            case .outdated: return "Your selection changed. Review it before publishing."
            case .cleanup: return "Changes were published, but the local file could not be updated. Check OpenStreetMap before retrying."
            }
        }
    }

    func save(_ object: OSMAnyObject, properties: [String: String]) throws {
        if (object.id < 0 && properties.isEmpty) || (object.id > 0 && properties == object.oldTags) {
            try discard(object.objectID)
            return
        }
        var edited = object
        edited.tag = properties.sorted { $0.key < $1.key }.map { Tag(k: $0.key, v: $0.value) }
        try set(Draft(object: edited, isDeletion: false), for: object.objectID)
    }

    func markForDeletion(_ object: OSMAnyObject) throws {
        guard object.id > 0 else { throw UploadError.invalidDeletion }
        try set(Draft(object: object, isDeletion: true), for: object.objectID)
    }

    func discard(_ id: OSMObjectID) throws {
        try set(nil, for: id)
    }

    private func set(_ draft: Draft?, for id: OSMObjectID) throws {
        if let readError { throw readError }
        guard changes[id] != draft else { return }
        var updated = changes
        updated[id] = draft
        try persist(updated)
        changes = updated
        onChange?()
    }

    private func persist(_ updated: [OSMObjectID: Draft]) throws {
        try JSONEncoder().encode(Array(updated.values)).write(to: file, options: .atomic)
    }

    func publish(_ selection: Set<OSMObjectID>, comment: String,
                 send: (Publication) async throws -> Void) async throws {
        guard !isPublishing else { throw StoreError.publishing }
        guard !selection.isEmpty else { throw UploadError.empty }
        let drafts = selection.compactMap { changes[$0] }
        guard drafts.count == selection.count else { throw StoreError.outdated }
        isPublishing = true
        defer { isPublishing = false }
        try await send(Publication(drafts: drafts, comment: comment))

        // A request can suspend for sign-in. Only acknowledge the exact versions sent.
        for draft in drafts where changes[draft.object.objectID] == draft {
            changes.removeValue(forKey: draft.object.objectID)
        }
        onChange?()
        do {
            try persist(changes)
        } catch {
            throw StoreError.cleanup
        }
    }
}
