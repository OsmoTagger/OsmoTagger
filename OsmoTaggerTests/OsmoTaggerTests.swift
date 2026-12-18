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
