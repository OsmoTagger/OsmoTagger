import GLMap
import SwiftUI
import XCTest
@testable import OsmoTagger

final class OsmoTaggerTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func object(_ number: Int, type: OSMObjectType = .node) throws -> OSMAnyObject {
        let json = """
        {"type":"\(type.rawValue)","id":\(number),"version":1,"changeset":1,"lat":1,"lon":2,
         "tag":[{"k":"name","v":"Original"}],"oldTags":{"name":"Original"},
         "nd":[],"nodes":{},"members":[],"vectorString":""}
        """
        return try JSONDecoder().decode(OSMAnyObject.self, from: Data(json.utf8))
    }

    @MainActor
    func testPartialPublicationSurvivesRestartAndKeepsNewerEdits() async throws {
        let dir = try directory()
        let store = DraftStore(directory: dir)
        let node = try object(7), way = try object(7, type: .closedway), newPoint = try object(-1)
        let removed = try object(8)
        try store.save(node, properties: ["name": "First"])
        try store.save(way, properties: ["name": "Keep me"])
        try store.save(newPoint, properties: ["name": "Cafe"])
        try store.markForDeletion(removed)
        XCTAssertEqual(store.changes.count, 4)
        try await store.publish([node.objectID, newPoint.objectID, removed.objectID], comment: "  ") { upload in
            let change = try upload.changeset()
            XCTAssertEqual(change.create.node.map(\.id), [-1])
            XCTAssertEqual(change.modify.node.map(\.id), [7])
            XCTAssertTrue(change.modify.way.isEmpty)
            XCTAssertEqual(change.delete.node.map(\.id), [8])
            XCTAssertFalse(upload.comment.isEmpty)
            try store.save(node, properties: ["name": "Second"])
            do {
                try await store.publish([node.objectID], comment: "") { _ in XCTFail("Duplicate upload") }
                XCTFail("A second publication was allowed")
            } catch DraftStore.StoreError.publishing {}
        }
        let restored = DraftStore(directory: dir)
        XCTAssertEqual(restored.changes.count, 2)
        XCTAssertEqual(restored.changes[way.objectID]?.object.properties["name"], "Keep me")
        XCTAssertEqual(restored.changes[node.objectID]?.object.properties["name"], "Second")
    }

    @MainActor
    func testFailureRetainsSelectionAndClosesChangeset() async throws {
        let dir = try directory()
        let store = DraftStore(directory: dir)
        let node = try object(2)
        try store.save(node, properties: ["name": "Retain"])
        var calls: [String] = []
        do {
            try await store.publish([node.objectID], comment: "A & B") { publication in
                var changes = try publication.changeset()
                try await OsmClient.upload(&changes, comment: publication.comment) { method, path, _ in
                    calls.append("\(method) \(path)")
                    if method == "POST" { throw URLError(.timedOut) }
                    return Data("42".utf8)
                }
            }
            XCTFail("Expected upload failure")
        } catch let error as URLError { XCTAssertEqual(error.code, .timedOut) }
        XCTAssertEqual(calls, ["PUT create", "POST 42/upload", "PUT 42/close"])
        XCTAssertFalse(store.isPublishing)
        XCTAssertEqual(store.changes.count, 1)
        XCTAssertEqual(DraftStore(directory: dir).changes, store.changes)
    }

    @MainActor
    func testCommentAndTagXMLAndFailedClose() async throws {
        let text = #"Café & "market" <west>"#
        let store = DraftStore(directory: try directory())
        let node = try object(23)
        try store.save(node, properties: ["name": text])
        var requests: [Data] = []
        try await store.publish([node.objectID], comment: text) { publication in
            var changes = try publication.changeset()
            try await OsmClient.upload(&changes, comment: publication.comment) { _, path, data in
                guard let data else { throw URLError(.timedOut) }
                requests.append(data)
                return Data("31\n".utf8)
            }
        }
        XCTAssertTrue(store.changes.isEmpty)
        XCTAssertEqual(requests.count, 2)
        for data in requests {
            let parser = XMLParser(data: data)
            let reader = TagReader()
            parser.delegate = reader
            XCTAssertTrue(parser.parse(), String(decoding: data, as: UTF8.self))
            XCTAssertEqual(reader.tags[reader.root == "osm" ? "comment" : "name"], text)
            if reader.root == "osmChange" {
                XCTAssertEqual(reader.changeset, "31")
            }
        }
    }

    @MainActor
    func testLegacyFilesAndDiscard() throws {
        let dir = try directory()
        let node = try object(5), relation = try object(5, type: .multipolygon)
        for (file, obj) in [("savedNodes.data", node), ("deletedNodes.data", relation)] {
            try JSONEncoder().encode([5: obj]).write(to: dir.appendingPathComponent(file))
        }
        let store = DraftStore(directory: dir)
        XCTAssertEqual(store.changes.count, 2)
        XCTAssertEqual(store.changes[relation.objectID]?.action, .delete)
        try store.discard(node.objectID)
        try store.discard(relation.objectID)
        XCTAssertTrue(DraftStore(directory: dir).changes.isEmpty)
    }

    @MainActor
    func testCorruptFileCannotBeOverwritten() throws {
        let dir = try directory()
        let file = dir.appendingPathComponent("pendingChanges.json")
        let bytes = Data("invalid".utf8)
        try bytes.write(to: file)
        let store = DraftStore(directory: dir)
        XCTAssertNotNil(store.readError)
        XCTAssertThrowsError(try store.save(object(2), properties: ["a": "b"]))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
    }

    @MainActor
    func testEmptyNewPointAndRemovingLastTag() throws {
        let store = DraftStore(directory: try directory())
        let newPoint = try object(-1), original = try object(10)
        try store.save(newPoint, properties: [:])
        XCTAssertTrue(store.changes.isEmpty)
        try store.save(original, properties: [:])
        XCTAssertEqual(store.changes[original.objectID]?.object.tag, [])
        try store.save(original, properties: original.oldTags)
        XCTAssertTrue(store.changes.isEmpty)
        XCTAssertThrowsError(try store.markForDeletion(newPoint))
        var blank = newPoint
        blank.tag = []
        XCTAssertThrowsError(try osmChange(sendObjs: [blank], deleteObjs: []))
        XCTAssertThrowsError(try osmChange(sendObjs: [], deleteObjs: []))
    }

    func testOSMIdentityAcrossXMLAndGeoJSON() async throws {
        let xml = """
        <osm version="0.6" generator="test">
          <node id="7000000001" version="1" lat="1" lon="2"><tag k="name" v="Corner"/></node>
          <node id="7000000002" version="1" lat="1.001" lon="2"/>
          <node id="7000000003" version="1" lat="1.001" lon="2.001"/>
          <way id="7000000001" version="1"><nd ref="7000000001"/><nd ref="7000000002"/><tag k="highway" v="path"/></way>
          <way id="7000000002" version="1">
            <nd ref="7000000001"/><nd ref="7000000002"/><nd ref="7000000003"/><nd ref="7000000001"/>
            <tag k="building" v="yes"/>
          </way>
          <relation id="7000000001" version="1">
            <member type="way" ref="7000000002" role="outer"/>
            <tag k="type" v="multipolygon"/><tag k="landuse" v="residential"/>
          </relation>
        </osm>
        """
        let data = try await MapData.parse(Data(xml.utf8))
        let node = OSMObjectID(kind: .node, number: 7000000001)
        let way = OSMObjectID(kind: .way, number: 7000000001)
        let area = OSMObjectID(kind: .way, number: 7000000002)
        let relation = OSMObjectID(kind: .relation, number: 7000000001)
        XCTAssertTrue(data.objects[node] is Node)
        XCTAssertTrue(data.objects[way] is Way)
        XCTAssertTrue(data.objects[relation] is Relation)
        let ids = (0 ..< data.vectors.count).compactMap { data.vectors[$0].objectID }
        XCTAssertTrue(ids.contains(node))
        XCTAssertTrue(ids.contains(way))
        XCTAssertTrue(ids.contains(area))
        XCTAssertTrue(ids.contains(relation))
        for index in 0 ..< data.vectors.count {
            let vector = data.vectors[index]
            let id = try XCTUnwrap(vector.objectID)
            let original = try XCTUnwrap(data.object(for: id, vector: vector))
            let restored = try JSONDecoder().decode(OSMAnyObject.self, from: JSONEncoder().encode(original))
            XCTAssertEqual(restored.vector?.objectID, id)
            if id == way { XCTAssertEqual(original.nodes.count, 2) }
            if id == area { XCTAssertEqual(original.type, .closedway) }
            if id == relation { XCTAssertEqual(original.members.first?.role, "outer") }
        }
    }

    func testMultiselectUsesCompleteValues() {
        var selection = TagValues("basketball; football;football")
        XCTAssertFalse(selection.values.contains("ball"))
        selection.toggle("ball")
        XCTAssertEqual(selection.rawValue, "basketball;football;ball")
        selection.toggle("football")
        XCTAssertEqual(selection.rawValue, "basketball;ball")
        selection.toggle("ball")
        selection.toggle("basketball")
        XCTAssertNil(selection.rawValue)
    }

    @MainActor
    func testOAuthCallbackMustMatchRequestAndRedirect() throws {
        let callback = try XCTUnwrap(URL(string: "https://osmotagger.github.io/oauth2/?code=abc&state=test"))
        XCTAssertEqual(try OsmClient.authorizationCode(from: callback, state: "test"), "abc")
        XCTAssertThrowsError(try OsmClient.authorizationCode(from: callback, state: "stale"))
        let other = try XCTUnwrap(URL(string: "https://example.org/oauth2/?code=abc&state=test"))
        XCTAssertThrowsError(try OsmClient.authorizationCode(from: other, state: "test"))
    }

    func testAccountMigrationSeparatesBothServersAndSupportsSignOut() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tokens = TokenStore(service: suite, defaults: defaults)
        let production = "access_token", development = "dev_access_token"
        defer {
            try? tokens.write(nil, for: production)
            try? tokens.write(nil, for: development)
            defaults.removePersistentDomain(forName: suite)
        }
        defaults.set("legacy", forKey: production)
        XCTAssertEqual(try tokens.read(production), "legacy")
        XCTAssertNil(defaults.object(forKey: production))
        XCTAssertEqual(try tokens.read(production), "legacy")
        try tokens.write("test", for: development)
        try tokens.write("renewed", for: production)
        XCTAssertEqual(try tokens.read(production), "renewed")
        XCTAssertEqual(try tokens.read(development), "test")
        try tokens.write(nil, for: production)
        XCTAssertNil(try tokens.read(production))
        XCTAssertEqual(try tokens.read(development), "test")
    }

    @MainActor
    func testReviewSelectionUpdatesPublishButtonWithoutMutatingDrafts() throws {
        let store = DraftStore(directory: try directory())
        let cafe = try object(-17)
        try store.save(cafe, properties: ["name": "Baker Street Café", "amenity": "cafe"])
        let review = SavedNodesViewController(store: store)
        review.loadViewIfNeeded()
        review.beginAppearanceTransition(true, animated: false)
        review.endAppearanceTransition()
        let table = try XCTUnwrap(review.view.subviews.compactMap { $0 as? UITableView }.first)
        let publish = try XCTUnwrap(review.view.subviews.compactMap { $0 as? UIButton }.first)
        let cell = review.tableView(table, cellForRowAt: IndexPath(row: 0, section: 1))
        let check = try XCTUnwrap(cell.accessoryView as? UIButton)
        XCTAssertEqual(cell.accessibilityValue, "Selected")
        XCTAssertTrue(publish.isEnabled)
        check.sendActions(for: .touchUpInside)
        XCTAssertEqual(cell.accessibilityValue, "Not selected")
        XCTAssertFalse(publish.isEnabled)
        check.sendActions(for: .touchUpInside)
        XCTAssertTrue(publish.isEnabled)
        XCTAssertEqual(store.changes.count, 1)
    }

    func testBundledPresetsResolveRealPathsAndRejectCorruptXML() throws {
        let catalog = try PresetCatalog.bundled()
        let cafe = try XCTUnwrap(catalog.itemPaths[["amenity": "cafe"]])
        XCTAssertEqual(catalog.items[cafe]?.name, "Cafe")
        XCTAssertFalse(catalog.chunks.isEmpty)
        XCTAssertTrue(Set(catalog.itemPaths.values).isSubset(of: catalog.items.keys))
        XCTAssertThrowsError(try PresetCatalog(data: Data("<presets>".utf8)))
    }

    @MainActor
    func testStaleOrEmptySelectionCannotStartAPublication() async throws {
        let store = DraftStore(directory: try directory())
        let cafe = try object(-17)
        try store.save(cafe, properties: ["amenity": "cafe"])
        let removed = try object(8)
        do {
            try await store.publish([cafe.objectID, removed.objectID], comment: "") { _ in
                XCTFail("Published a stale selection")
            }
            XCTFail("Expected an outdated selection")
        } catch DraftStore.StoreError.outdated {}
        do {
            try await store.publish([], comment: "") { _ in XCTFail("Published an empty selection") }
            XCTFail("Expected an empty selection error")
        } catch UploadError.empty {}
        XCTAssertEqual(Set(store.changes.keys), [cafe.objectID])
    }
}

private final class TagReader: NSObject, XMLParserDelegate {
    var root: String?
    var changeset: String?
    var tags: [String: String] = [:]
    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?,
                qualifiedName _: String?, attributes: [String: String]) {
        if root == nil { root = name }
        if name == "node" { changeset = attributes["changeset"] }
        if name == "tag", let key = attributes["k"] { tags[key] = attributes["v"] }
    }
}

extension OsmoTaggerTests {
    func testPresetDefaultsPreserveExistingValuesAndFixedTagsAreExplicit() throws {
        let catalog = try PresetCatalog.bundled()
        let building = try XCTUnwrap(catalog.names["Building"].flatMap { catalog.items[$0] })
        let preset = PresetTags(building.elements)
        XCTAssertEqual(preset.applying(to: [:])["building"], "yes")
        let current = ["building": "house", "name": "Home", "building:levels": "3"]
        XCTAssertEqual(preset.applying(to: current), current)

        let road = try XCTUnwrap(catalog.names["Bicycle Road"].flatMap { catalog.items[$0] })
        let updated = PresetTags(road.elements).applying(to: ["highway": "service", "vehicle": "private"])
        XCTAssertEqual(updated["highway"], "service")
        XCTAssertEqual(updated["vehicle"], "private")
        XCTAssertEqual(updated["bicycle_road"], "yes")
    }

    func testSearchAndTagCompletionsUseTheCatalog() throws {
        let catalog = try PresetCatalog.bundled()
        let index = catalog.index
        for query in ["Café", "coffee shop", "amenity=cafe", "кавярня"] {
            XCTAssertEqual(index.search(query, for: .node).first?.item, "Cafe", query)
        }
        XCTAssertFalse(index.search("amenity=cafe", for: .way).contains { $0.item == "Cafe" })
        XCTAssertTrue(index.search("   ", for: .node).isEmpty)
        XCTAssertTrue(index.suggestKeys("open", excluding: [:]).contains("opening_hours"))
        XCTAssertFalse(index.suggestKeys("na", excluding: ["name": "Present"]).contains("name"))
        XCTAssertTrue(index.suggestValues("caf", for: "amenity").contains("cafe"))
        XCTAssertFalse(index.suggestValues("caf", for: "name").contains("cafe"))
        XCTAssertNil(index.title(for: "amenity"))
        XCTAssertEqual(index.title(for: "opening_hours"), "Opening hours")
        let hours = index.suggestValues("08:30", for: "opening_hours")
        XCTAssertTrue(hours.contains("08:30-12:30,15:30-20:00"))
        XCTAssertFalse(hours.contains { $0.contains("|") })
        let match = try XCTUnwrap(catalog.search("building = house", for: .closedway).first)
        XCTAssertEqual(match.item.name, "Residential Building")
        XCTAssertEqual(match.tags.applying(to: [:]), ["building": "house"])
        XCTAssertTrue(catalog.search("building=house", for: .way).isEmpty)
    }

    func testRecentPresetsAreDistinctPersistentAndFilteredByGeometry() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let catalog = try PresetCatalog.bundled()
        let cafe = try XCTUnwrap(catalog.names["Cafe"])
        let road = try XCTUnwrap(catalog.names["Bicycle Road"])
        let recent = RecentPresets(defaults: defaults)
        recent.record(cafe)
        recent.record(road)
        recent.record(cafe)
        let restored = RecentPresets(defaults: defaults)
        XCTAssertEqual(restored.items(in: catalog, for: .closedway).compactMap(\.path), [cafe, road])
        XCTAssertEqual(restored.items(in: catalog, for: .way).compactMap(\.path), [road])
        XCTAssertEqual(restored.items(in: catalog, for: .node).compactMap(\.path), [cafe])
    }

    @MainActor
    func testUndoAndRedoSaveWholeEditsAndResetAfterBranching() throws {
        let dir = try directory()
        let store = DraftStore(directory: dir)
        let original = try object(32)
        let session = TagEditSession(object: original, store: store)
        let updated = ["name": "Museum", "tourism": "museum"]
        try session.apply(updated)
        try session.apply(updated)
        XCTAssertEqual(session.draft?.tagChanges, [
            TagChange(key: "name", before: "Original", after: "Museum"),
            TagChange(key: "tourism", before: nil, after: "museum"),
        ])
        try session.undo()
        XCTAssertTrue(DraftStore(directory: dir).changes.isEmpty)
        XCTAssertFalse(session.canUndo)
        XCTAssertTrue(session.canRedo)
        try session.redo()
        XCTAssertEqual(DraftStore(directory: dir).changes[original.objectID]?.object.properties, updated)
        try session.set(original.oldTags["name"], for: "name")
        XCTAssertEqual(session.draft?.tagChanges, [TagChange(key: "tourism", before: nil, after: "museum")])
        try session.undo()
        try session.set(nil, for: "name")
        XCTAssertFalse(session.canRedo)
        XCTAssertEqual(session.draft?.tagChanges.first, TagChange(key: "name", before: "Original", after: nil))
        try session.discard()
        XCTAssertFalse(session.canUndo)
        XCTAssertEqual(session.tags, original.oldTags)
    }

    @MainActor
    func testHistoryDoesNotAdvanceOnFailedWrite() throws {
        let dir = try directory()
        let session = TagEditSession(object: try object(2), store: DraftStore(directory: dir))
        try session.set("Local", for: "name")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("blocked"), withIntermediateDirectories: false)
        let file = dir.appendingPathComponent("pendingChanges.json")
        try FileManager.default.moveItem(at: file, to: dir.appendingPathComponent("blocked/old.json"))
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try session.undo())
        XCTAssertTrue(session.canUndo)
        XCTAssertFalse(session.canRedo)
        XCTAssertEqual(session.tags["name"], "Local")
        XCTAssertEqual(session.draft?.object.properties, session.tags)
    }

    @MainActor
    func testChangesUseOriginalTagsForDeletionAndNoBaseForCreation() throws {
        let original = try object(18)
        let deletion = Draft(object: original, isDeletion: true)
        XCTAssertEqual(deletion.tagChanges, [TagChange(key: "name", before: "Original", after: nil)])
        let creation = Draft(object: try object(-18), isDeletion: false)
        XCTAssertEqual(creation.tagChanges, [TagChange(key: "name", before: nil, after: "Original")])
    }

    @MainActor
    private func fields(in view: UIView) -> [UITextField] {
        if let field = view as? UITextField { return [field] }
        return view.subviews.flatMap { fields(in: $0) }
    }

    @MainActor
    func testEmptyPresetNameEditsOnlyValueAndReopensPrefilled() throws {
        let store = DraftStore(directory: try directory())
        var cafe = try object(20)
        cafe.tag = [Tag(k: "amenity", v: "cafe")]
        cafe.oldTags = cafe.properties
        let session = TagEditSession(object: cafe, store: store)
        let item = Item(name: "Cafe", icon: nil, type: [.node], elements: [.text(text: "Name", key: "name")])
        let controller = ItemTagsViewController(item: item, session: session)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let row = IndexPath(row: 0, section: 0)
        controller.tableView(controller.tableView, didSelectRowAt: row)
        let input = try XCTUnwrap(controller.inputCell(at: row))
        let controls = fields(in: input)
        XCTAssertEqual(controls.count, 1)
        XCTAssertEqual(input.key, "name")
        XCTAssertFalse(input.canSave)
        let value = try XCTUnwrap(controls.first)
        value.text = "Кавярня"
        value.sendActions(for: .editingChanged)
        XCTAssertTrue(controller.finishInput())
        XCTAssertEqual(store.changes[cafe.objectID]?.object.properties, ["amenity": "cafe", "name": "Кавярня"])
        controller.tableView(controller.tableView, didSelectRowAt: row)
        XCTAssertEqual(controller.inputCell(at: row)?.value, "Кавярня")
        XCTAssertTrue(controller.finishInput(save: false))
        try session.undo()
        XCTAssertTrue(store.changes.isEmpty)
    }

    @MainActor
    func testManualEntryRejectsDuplicateKeysAndChoosesKeyboard() throws {
        let cell = TagInputCell(key: nil, title: nil, tags: ["name": "Home"], choices: [])
        let inputs = fields(in: cell)
        let key = try XCTUnwrap(inputs.first { $0.accessibilityIdentifier == "tag.key" })
        let value = try XCTUnwrap(inputs.first { $0.accessibilityIdentifier == "tag.value" })
        key.text = " name "
        value.text = "Other"
        key.sendActions(for: .editingChanged)
        XCTAssertFalse(cell.canSave)
        key.text = "contact:phone"
        key.sendActions(for: .editingChanged)
        XCTAssertTrue(cell.canSave)
        XCTAssertEqual(value.keyboardType, .phonePad)
        XCTAssertEqual(TagInputCell.keyboard(for: "website"), .URL)
        XCTAssertEqual(TagInputCell.keyboard(for: "email"), .emailAddress)
        value.text = "   "
        value.sendActions(for: .editingChanged)
        XCTAssertFalse(cell.canSave)
    }

    @MainActor
    func testRevertOneTagAndSwitchToAnotherObject() throws {
        let store = DraftStore(directory: try directory())
        let source = try object(711)
        try store.save(source, properties: ["name": "New", "tourism": "museum"])
        let draft = try XCTUnwrap(store.changes[source.objectID])
        let editor = EditObjectViewController(object: draft.object, store: store, review: true)
        editor.loadViewIfNeeded()
        let row = IndexPath(row: 0, section: 0)
        let cell = try XCTUnwrap(editor.tableView(editor.tableView, cellForRowAt: row) as? TagChangeCell)
        let button = try XCTUnwrap(cell.accessoryView as? UIButton)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(store.changes[source.objectID]?.object.properties, ["name": "Original", "tourism": "museum"])
        XCTAssertTrue(editor.session.canUndo)
        XCTAssertEqual(editor.tableView(editor.tableView, numberOfRowsInSection: 0), 1)
        editor.updateViewController(newObject: try object(712))
        XCTAssertFalse(editor.session.canUndo)
        XCTAssertEqual(editor.session.tags, ["name": "Original"])
        XCTAssertEqual(store.changes[source.objectID]?.tagChanges.map(\.key), ["tourism"])
    }

    @MainActor
    func testConflictingLinkedPresetDoesNotOverwriteWithoutConfirmation() throws {
        let store = DraftStore(directory: try directory())
        let session = TagEditSession(object: try object(25), store: store)
        try session.set("cafe", for: "amenity")
        let item = Item(name: "Restaurant", icon: nil, type: [.node], elements: [.key(key: "amenity", value: "restaurant")])
        let controller = ItemTagsViewController(item: item, session: session)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        controller.tableView(controller.tableView, didSelectRowAt: IndexPath(row: 0, section: 0))
        let alert = try XCTUnwrap(controller.presentedViewController as? UIAlertController)
        XCTAssertTrue(alert.message?.contains("cafe → restaurant") == true)
        XCTAssertEqual(alert.actions.map(\.style), [.cancel, .destructive])
        XCTAssertEqual(session.tags["amenity"], "cafe")
        XCTAssertEqual(session.draft?.object.properties["amenity"], "cafe")
    }
}

extension OsmoTaggerTests {
    func testWeeklyHoursBreakAndWeekend() throws {
        var draft = OpeningHoursDraft("")
        XCTAssertFalse(draft.canSave)
        draft.week.groups.append(.init(days: WeeklyHours.weekdays))
        draft.week.groups[0].addBreak()
        draft.week.groups.append(.init(days: draft.week.unusedDays, periods: [.init(start: 600, end: 840)]))
        draft.week.holidaysClosed = true
        XCTAssertTrue(draft.canSave)
        let text = "Mo-Fr 09:00-13:00,14:00-18:00; Sa-Su 10:00-14:00; PH off"
        XCTAssertEqual(draft.value, text)
        let week = try XCTUnwrap(WeeklyHours.parse(text))
        XCTAssertEqual(week.text, text)
        XCTAssertTrue(week.unusedDays.isEmpty)
        XCTAssertEqual(week.groups[0].periods.count, 2)
        XCTAssertEqual(week.groups[1].days, [5, 6])
        XCTAssertTrue(week.holidaysClosed)
    }

    func testOpeningHoursRetainOriginalTextUntilEdited() throws {
        XCTAssertTrue(OpeningHoursDraft("24/7", isNew: true).canSave)
        XCTAssertFalse(OpeningHoursDraft("24/7").canSave)
        let original = "  Fr-Mo 8:30-12:30, 15:30-20:00; Tu,We closed; PH off  "
        var draft = OpeningHoursDraft(original)
        XCTAssertFalse(draft.isText)
        XCTAssertEqual(draft.week.groups.first?.days, [0, 4, 5, 6])
        XCTAssertEqual(draft.week.unusedDays, [3])
        draft.showText()
        XCTAssertEqual(draft.raw, original)
        XCTAssertTrue(draft.showSchedule())
        XCTAssertEqual(draft.value, original)
        XCTAssertFalse(draft.canSave)
        draft.week.groups[0].periods[0].start = 540
        XCTAssertEqual(draft.value, "Mo,Fr-Su 09:00-12:30,15:30-20:00; Tu-We off; PH off")
        draft.week.groups[0].periods[0].start = 510
        XCTAssertEqual(draft.value, original)
        draft.showText()
        draft.raw = "08:30-12:30,15:30-20:00"
        XCTAssertTrue(draft.showSchedule())
        XCTAssertEqual(draft.week.groups.first?.days, WeeklyHours.allDays)
        XCTAssertEqual(draft.value, draft.raw)
    }

    func testMidnightAndAlwaysOpen() throws {
        for input in ["24/7", "Mo-Su 00:00-24:00", "00:00-00:00"] {
            let week = try XCTUnwrap(WeeklyHours.parse(input))
            XCTAssertEqual(week.groups.first?.kind, .allDay)
            XCTAssertEqual(week.text, "24/7")
        }
        let midnight = try XCTUnwrap(WeeklyHours.parse("Su 18:45-00:00"))
        XCTAssertEqual(midnight.text, "Su 18:45-24:00")
        XCTAssertTrue(midnight.groups[0].spillDays.isEmpty)
        var week = try XCTUnwrap(WeeklyHours.parse("24/7; PH off"))
        week.groups[0].days.remove(6)
        XCTAssertEqual(week.text, "Mo-Sa 00:00-24:00; PH off")
    }

    func testOvernightHoursAvoidOverwritingThePreviousNight() throws {
        var week = try XCTUnwrap(WeeklyHours.parse("Mo-Fr 22:00-02:00"))
        week.groups.append(.init(days: [5], periods: [.init(start: 1200, end: 60)]))
        XCTAssertEqual(week.text, "Mo-Fr 22:00-02:00, Sa 20:00-01:00")
        XCTAssertEqual(WeeklyHours.parse(week.text)?.text, week.text)
        XCTAssertNil(WeeklyHours.parse("Mo-Fr 22:00-02:00; Sa 20:00-01:00"))
        week.groups[1].periods[0].start = 60
        week.groups[1].periods[0].end = 360
        XCTAssertNotNil(week.issue)
        XCTAssertNil(WeeklyHours.parse("Su 20:00-03:00, Mo 02:00-07:00"))
        XCTAssertNil(WeeklyHours.parse("Mo-Fr 22:00-02:00; Sa off"))
        XCTAssertNotNil(WeeklyHours.parse("Su 20:00-03:00, Mo 03:00-07:00"))
    }

    func testComplexOpeningHoursRequireExplicitReplacement() {
        for source in ["sunrise-sunset", "Apr-Oct 10:00-12:00", "Mo 12:00+", "24/7; We 12:00-13:00 off",
                       "Sa 10:00-11:00 \"by appointment\"", "Mo-Fr 09:00-17:00; Fr 08:00-15:00",
                       "Mo 12:00-12:00", "PH off", "Mo 09:00-17:00 || unknown"] {
            var draft = OpeningHoursDraft(source)
            XCTAssertTrue(draft.isText, source)
            XCTAssertFalse(draft.showSchedule(), source)
            XCTAssertEqual(draft.value, source)
            XCTAssertFalse(draft.canSave)
            XCTAssertTrue(draft.showSchedule(replacing: true))
            XCTAssertFalse(draft.canSave)
            XCTAssertEqual(draft.original, source)
        }
    }

    func testInvalidScheduleCannotBeSavedFromTheForm() {
        for source in ["Mo 25:00-18:00", "Mo 23:00-24:01", "Mo 12:60-13:00", "Mo 09:00-17:00,12:00-18:00",
                       "Mo 09:00-18:00;", "Mo 00:00-24:00,", "Mo 08:00-18:00; SH off"] {
            XCTAssertNil(WeeklyHours.parse(source), source)
        }
        var draft = OpeningHoursDraft("")
        draft.week.groups.append(.init(days: []))
        XCTAssertFalse(draft.canSave)
        draft.week.groups[0].days = [0]
        draft.week.groups[0].periods[0].end = 540
        XCTAssertFalse(draft.canSave)
        draft.week.groups[0].periods[0].end = 1080
        draft.week.groups.append(.init(days: [0]))
        XCTAssertFalse(draft.canSave)
        draft.week.groups.removeLast()
        XCTAssertTrue(draft.canSave)
        draft.showText()
        draft.raw = String(repeating: "a", count: 256)
        XCTAssertFalse(draft.canSave)
    }

    @MainActor
    func testOpeningHoursOnNewTagUsesOneUndoStepAndProtectsExistingValue() throws {
        let store = DraftStore(directory: try directory())
        let source = try object(27)
        let editor = EditObjectViewController(object: source, store: store)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let nav = UINavigationController(rootViewController: editor)
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        let row = IndexPath(row: 1, section: 0)
        editor.beginInput(at: row, key: nil)
        let input = try XCTUnwrap(editor.inputCell(at: row))
        let key = try XCTUnwrap(fields(in: input).first { $0.accessibilityIdentifier == "tag.key" })
        key.text = WeeklyHours.key
        key.sendActions(for: .editingChanged)
        UIView.performWithoutAnimation { input.focus() }
        let host = try XCTUnwrap(nav.presentedViewController as? UIHostingController<OpeningHoursEditor>)
        XCTAssertTrue(store.changes.isEmpty)
        let hours = "Mo-Fr 09:00-12:00,13:00-17:00; PH off"
        try host.rootView.save(hours)
        XCTAssertFalse(editor.isAdding)
        XCTAssertEqual(store.changes[source.objectID]?.object.properties, ["name": "Original", WeeklyHours.key: hours])
        XCTAssertThrowsError(try host.rootView.save("24/7"))
        try editor.session.undo()
        XCTAssertTrue(store.changes.isEmpty)
        XCTAssertFalse(editor.session.canUndo)
        try editor.session.redo()
        XCTAssertEqual(editor.session.tags[WeeklyHours.key], hours)
    }

    @MainActor
    func testChangesUseASheetOrResizeBesideTheMap() throws {
        let root = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController as? MapViewController }.first)
        let view = try XCTUnwrap(root.view)
        let map = try XCTUnwrap(view.subviews.first { $0 is GLMapView })
        let review = try XCTUnwrap(view.subviews.compactMap { $0 as? SavedObjectButton }.first)
        let initial = view.bounds
        let position = AppSettings.settings.lastBbox
        defer {
            view.bounds = initial
            view.layoutIfNeeded()
            AppSettings.settings.lastBbox = position
        }
        UIView.performWithoutAnimation { review.sendActions(for: .touchUpInside) }
        guard root.traitCollection.userInterfaceIdiom == .pad && initial.width >= 640 else {
            let sheet = try XCTUnwrap(root.presentedViewController as? SheetNavigationController)
            XCTAssertTrue(sheet.topViewController is SavedNodesViewController)
            sheet.dismiss(animated: false)
            return
        }
        let sidebar = try XCTUnwrap(root.children.compactMap { $0 as? SheetNavigationController }.first)
        defer { UIView.performWithoutAnimation { sidebar.tapCloseClosure?() } }
        for (windowWidth, panelWidth) in [(1024, 400), (680, 360), (640, 320), (540, 320), (375, 320), (900, 400)] {
            view.bounds.size.width = CGFloat(windowWidth)
            view.layoutIfNeeded()
            XCTAssertEqual(map.frame.minY, view.bounds.minY, accuracy: 1)
            XCTAssertEqual(sidebar.view.frame.width, CGFloat(panelWidth), accuracy: 1)
            XCTAssertEqual(map.frame.width, CGFloat(max(320, windowWidth - panelWidth)), accuracy: 1)
        }
    }

    @MainActor
    func testBuildingStaysAlignedAboveEditor() async throws {
        let root = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController as? MapViewController }.first)
        let map = try XCTUnwrap(root.view.subviews.compactMap { $0 as? GLMapView }.first)
        let changes = try XCTUnwrap(root.view.subviews.compactMap { $0 as? SavedObjectButton }.first)
        let controls = try XCTUnwrap(root.view.subviews.compactMap { $0 as? MapZoomButtonsView }.first)
        let json = """
        {"type":"Feature","properties":{"building":"residential"},"geometry":{"type":"Polygon",
         "coordinates":[[[21,52],[21.0005,52],[21.0005,52.0003],[21,52.0003],[21,52]]]}}
        """
        let objects = try GLMapVectorObject.createVectorObjects(fromGeoJSONData: Data(json.utf8))
        let vector = try XCTUnwrap(objects[0] as? GLMapVectorPolygon)
        let building = OSMAnyObject(type: .multipolygon, id: 6407025, version: 1, changeset: 1, lat: nil, lon: nil,
                                    tag: [Tag(k: "building", v: "residential")], nd: [], nodes: [:], members: [], vector: vector)
        let position = AppSettings.settings.lastBbox
        let center = map.mapCenter, scale = map.mapScale, angle = map.mapAngle
        defer {
            map.cancelMapAnimations()
            map.mapCenter = center
            map.mapScale = scale
            map.mapAngle = angle
            AppSettings.settings.lastBbox = position
        }
        map.mapCenter = vector.bbox.center
        map.mapAngle = 37
        map.mapZoomLevel = 15
        UIView.performWithoutAnimation { changes.sendActions(for: .touchUpInside) }
        let sheet = root.presentedViewController as? SheetNavigationController
        let nav = try XCTUnwrap(sheet ?? root.children.compactMap { $0 as? SheetNavigationController }.first)
        nav.sheetPresentationController?.selectedDetentIdentifier = .medium
        nav.setViewControllers([EditObjectViewController(object: building)], animated: false)

        func checkFocus(aboveSheet: Bool, zoom: Double, angle: Float, line: UInt = #line) async throws {
            let focus = CGPoint(x: map.bounds.midX, y: aboveSheet ? map.bounds.midY / 2 : map.bounds.midY)
            for _ in 0 ..< 100 {
                let state = map.state
                let point = map.makeDisplayPoint(from: vector.bbox.center)
                if abs(state.zoom - zoom) < 0.01, abs(state.angle - angle) < 0.01,
                   abs(point.x - focus.x) < 1, abs(point.y - focus.y) < 1 { break }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            // An offset origin moves markers but leaves GLMap's vector outlines behind.
            XCTAssertEqual(map.state.origin, CGPoint(x: 0.5, y: 0.5), line: line)
            XCTAssertEqual(map.state.zoom, zoom, accuracy: 0.01, line: line)
            XCTAssertEqual(map.state.angle, angle, accuracy: 0.01, line: line)
            let point = map.makeDisplayPoint(from: vector.bbox.center)
            XCTAssertEqual(point.x, focus.x, accuracy: 1, line: line)
            XCTAssertEqual(point.y, focus.y, accuracy: 1, line: line)
        }

        try await checkFocus(aboveSheet: sheet != nil, zoom: 18, angle: 37)
        controls.plusButton.sendActions(for: .touchUpInside)
        try await checkFocus(aboveSheet: sheet != nil, zoom: 19, angle: 37)
        controls.angleButton.sendActions(for: .touchUpInside)
        try await checkFocus(aboveSheet: sheet != nil, zoom: 19, angle: 0)
        if let sheet {
            sheet.dismiss(animated: false)
        } else {
            UIView.performWithoutAnimation { nav.tapCloseClosure?() }
        }
        // The sidebar leaves its parent in the animation completion, even without animations.
        for _ in 0 ..< 100 {
            if nav.parent == nil, nav.presentingViewController == nil { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(nav.parent)
        XCTAssertNil(nav.presentingViewController)
        try await checkFocus(aboveSheet: false, zoom: 19, angle: 0)
    }
}
