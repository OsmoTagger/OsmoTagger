import GLMap
import GLMapCore
import GLMapSwift
import UIKit

struct MapArea {
    let west, south, east, north: Double

    init(center: GLMapGeoPoint) {
        let radius = 0.0045
        west = max(-180, center.lon - radius)
        east = min(180, center.lon + radius)
        south = max(-90, center.lat - radius)
        north = min(90, center.lat + radius)
    }

    func contains(_ point: GLMapGeoPoint) -> Bool {
        (west ... east).contains(point.lon) && (south ... north).contains(point.lat)
    }

    func outline() -> GLMapVectorObject? {
        let builder = GeometryBuilder()
        let start = GLMapPoint(lat: north, lon: west)
        builder.addLine([start, GLMapPoint(lat: north, lon: east), GLMapPoint(lat: south, lon: east),
                         GLMapPoint(lat: south, lon: west), start])
        let line = builder.build()
        line?.setValue("map", forKey: "bbox")
        return line
    }
}

// Build the XML index and geometry off the UI thread, then publish both together.
struct MapData {
    let objects: [OSMObjectID: Any]
    let vectors: GLMapVectorObjectArray

    static func parse(_ data: Data) async throws -> MapData {
        let parser = XMLParser(data: data)
        let index = OSMXmlParser()
        parser.delegate = index
        guard parser.parse() else { throw parser.parserError ?? OSMError("Invalid map data.") }
        try Task.checkCancellation()

        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let xml = base.appendingPathExtension("osm")
        let json = base.appendingPathExtension("geojson")
        defer {
            try? FileManager.default.removeItem(at: xml)
            try? FileManager.default.removeItem(at: json)
        }
        try data.write(to: xml)
        if let message = osmium_convert(xml.path, json.path) {
            throw OSMError("Could not read the downloaded area. \(message)")
        }
        let vectors = try GLMapVectorObject.createVectorObjects(fromGeoJSONData: Data(contentsOf: json))
        return MapData(objects: index.objects, vectors: vectors)
    }

    func object(for id: OSMObjectID, vector: GLMapVectorObject) -> OSMAnyObject? {
        switch objects[id] {
        case let node as Node:
            return OSMAnyObject(type: .node, id: node.id, version: node.version, changeset: node.changeset,
                                lat: node.lat, lon: node.lon, tag: node.tag, nd: [], nodes: [:], members: [], vector: vector)
        case let way as Way:
            guard let first = way.nd.first else { return nil }
            var nodes: [Int: Node] = [:]
            for ref in way.nd {
                nodes[ref.ref] = objects[OSMObjectID(kind: .node, number: ref.ref)] as? Node
            }
            return OSMAnyObject(type: first.ref == way.nd.last?.ref ? .closedway : .way, id: way.id,
                                version: way.version, changeset: way.changeset, lat: nil, lon: nil, tag: way.tag,
                                nd: way.nd, nodes: nodes, members: [], vector: vector)
        case let relation as Relation:
            return OSMAnyObject(type: .multipolygon, id: relation.id, version: relation.version,
                                changeset: relation.changeset, lat: nil, lon: nil, tag: relation.tag,
                                nd: [], nodes: [:], members: relation.member, vector: vector)
        default:
            return nil
        }
    }
}

@MainActor
final class MapClient {
    weak var delegate: MapClientProtocol?
    private let settings = AppSettings.settings
    private var source: MapData?
    private var savedVectors = GLMapVectorObjectArray()
    private let sourceLayer = GLMapVectorLayer(drawOrder: 0)
    private let savedLayer = GLMapVectorLayer(drawOrder: 1)
    private let boundaryLayer = GLMapVectorLayer(drawOrder: 2)
    let tappedLayer = GLMapVectorLayer(drawOrder: 3)
    private(set) var area: MapArea?
    private var activeDownload: UUID?

    init() {
        Log("App started \(Date().formatted()). Test server: \(settings.isDevServer)")
        settings.frameVisibilityChanged = { [weak self] in self?.updateBoundary() }
        Task {
            do {
                let catalog = try await Task.detached(priority: .userInitiated) {
                    try PresetCatalog.bundled()
                }.value
                settings.catalog = catalog
                Log("\(catalog.items.count) presets, \(catalog.chunks.count) chunks")
            } catch {
                settings.presetLoadingFailed = true
                Log("Could not load presets. \(error.localizedDescription)")
            }
            NotificationCenter.default.post(name: .presetsLoaded, object: nil)
        }
    }

    func clearSource() {
        activeDownload = nil
        source = nil
        area = nil
        delegate?.removeDrawble(layer: sourceLayer)
        delegate?.removeDrawble(layer: boundaryLayer)
        delegate?.removeDrawble(layer: tappedLayer)
        delegate?.endDownload()
    }

    func download(around center: GLMapGeoPoint) async throws {
        let requestID = UUID()
        activeDownload = requestID
        delegate?.startDownload()
        defer {
            if activeDownload == requestID {
                activeDownload = nil
                delegate?.endDownload()
            }
        }
        let bounds = MapArea(center: center)
        let data = try await OsmClient.client.downloadOSMData(longitudeDisplayMin: bounds.west, latitudeDisplayMin: bounds.south,
                                                             longitudeDisplayMax: bounds.east, latitudeDisplayMax: bounds.north)
        try Task.checkCancellation()
        let result = try await MapData.parse(data)
        try Task.checkCancellation()
        guard activeDownload == requestID else { return }
        install(result, area: bounds)
    }

    private func install(_ result: MapData, area bounds: MapArea) {
        source = result
        area = bounds
        delegate?.removeDrawble(layer: sourceLayer)
        sourceLayer.setVectorObjects(result.vectors, with: MapStyles.sourceStyle, completion: nil)
        delegate?.addDrawble(layer: sourceLayer)
        updateBoundary()
    }

    private func updateBoundary() {
        delegate?.removeDrawble(layer: boundaryLayer)
        guard !settings.sourceFrameisHidden, let line = area?.outline() else { return }
        boundaryLayer.setVectorObject(line, with: MapStyles.sourceStyle, completion: nil)
        delegate?.addDrawble(layer: boundaryLayer)
    }

    func objects(at position: CGPoint, in state: GLMapViewState) -> [OSMAnyObject] {
        let touch = state.makeMapPoint(fromDisplay: position)
        var seen = Set<OSMObjectID>()
        var result: [OSMAnyObject] = []
        for vectors in [savedVectors, source?.vectors].compactMap({ $0 }) {
            for index in 0 ..< vectors.count {
                let vector = vectors[index]
                var nearest = touch
                guard state.findNearestPoint(&nearest, nearObject: vector, maxDistance: 20) else { continue }
                if let polygon = vector as? GLMapVectorPolygon {
                    nearest = touch
                    guard state.findNearestPoint(&nearest, nearObject: polygon.buildOutline(), maxDistance: 20) else { continue }
                }
                guard let id = vector.objectID, seen.insert(id).inserted else { continue }
                if let object = source?.object(for: id, vector: vector) ?? settings.drafts.changes[id]?.object {
                    result.append(object)
                }
            }
        }
        delegate?.removeDrawble(layer: tappedLayer)
        if result.count > 1 {
            let vectors = GLMapVectorObjectArray()
            for object in result {
                if let vector = object.vector { vectors.add(vector) }
            }
            tappedLayer.setVectorObjects(vectors, with: MapStyles.tappedStyle, completion: nil)
            delegate?.addDrawble(layer: tappedLayer)
        }
        return result
    }

    func showSavedObjects() {
        // Replace the previous hit-test layer. Never append drafts to the raw map data.
        let vectors = GLMapVectorObjectArray()
        for (id, draft) in settings.drafts.changes where !draft.isDeletion {
            guard let vector = draft.object.vector else { continue }
            vector.setValue(String(id.number), forKey: "@id")
            vector.setValue(id.kind.rawValue, forKey: "@type")
            vectors.add(vector)
        }
        savedVectors = vectors
        delegate?.removeDrawble(layer: savedLayer)
        guard vectors.count > 0 else { return }
        savedLayer.setVectorObjects(vectors, with: MapStyles.savedStyle, completion: nil)
        delegate?.addDrawble(layer: savedLayer)
    }
}

extension Notification.Name {
    static let presetsLoaded = Notification.Name("OsmoTagger.presetsLoaded")
}
