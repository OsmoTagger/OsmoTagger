// структура xml файла для создания changeSet'а и для чтения входящего xml с данными немного разная

import Foundation
#if canImport(GLMap)
import GLMap
#endif
import XMLCoder

// MARK: changeSet structures

struct osmChange: Encodable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.version:
            return .attribute
        case CodingKeys.generator:
            return .attribute
        default:
            return .element
        }
    }

    let version = "0.6"
    let generator = "OsmoTagger"
    var modify: Modify
    var create: Create
    var delete: Delete
    enum CodingKeys: String, CodingKey {
        case version
        case generator
        case modify
        case create
        case delete
    }
    
    init(sendObjs: [OSMAnyObject], deleteObjs: [OSMAnyObject]) throws {
        guard !sendObjs.isEmpty || !deleteObjs.isEmpty else { throw UploadError.empty }
        var delete = Delete(node: [], way: [], relation: [])
        for object in deleteObjs {
            guard object.id > 0 else { throw UploadError.invalidDeletion }
            switch object.type {
            case .node:
                guard let node = object.getNode() else { throw UploadError.invalidObject(object.id) }
                delete.node.append(node)
            case .way, .closedway:
                let way = object.getWay()
                delete.way.append(way)
            case .multipolygon:
                let relation = object.getRelation()
                delete.relation.append(relation)
            }
        }
        self.delete = delete
        var create = Create(node: [], way: [])
        var modify = Modify(node: [], way: [], relation: [])
        for object in sendObjs {
            guard object.id != 0 else { throw UploadError.invalidObject(object.id) }
            if object.id < 0 {
                guard !object.tag.isEmpty else { throw UploadError.untaggedPoint }
                switch object.type {
                case .node:
                    guard let node = object.getNode() else { throw UploadError.invalidObject(object.id) }
                    create.node.append(node)
                case .way, .closedway:
                    let way = object.getWay()
                    create.way.append(way)
                case .multipolygon:
                    throw UploadError.invalidObject(object.id)
                }
            } else {
                switch object.type {
                case .node:
                    guard let node = object.getNode() else { throw UploadError.invalidObject(object.id) }
                    modify.node.append(node)
                case .way, .closedway:
                    let way = object.getWay()
                    modify.way.append(way)
                case .multipolygon:
                    let relation = object.getRelation()
                    modify.relation.append(relation)
                }
            }
        }
        self.create = create
        self.modify = modify
    }
    
    mutating func setChangesetID(id: Int) {
        for index in modify.node.indices {
            modify.node[index].changeset = id
        }
        for index in modify.way.indices {
            modify.way[index].changeset = id
        }
        for index in modify.relation.indices {
            modify.relation[index].changeset = id
        }
        
        for index in create.node.indices {
            create.node[index].changeset = id
        }
        for index in create.way.indices {
            create.way[index].changeset = id
        }
        
        for index in delete.node.indices {
            delete.node[index].changeset = id
        }
        for index in delete.way.indices {
            delete.way[index].changeset = id
        }
        for index in delete.relation.indices {
            delete.relation[index].changeset = id
        }
    }
}

struct Modify: Codable {
    var node: [Node]
    var way: [Way]
    var relation: [Relation]
}

struct Create: Codable {
    var node: [Node]
    var way: [Way]
}

struct Delete: Codable {
    var node: [Node]
    var way: [Way]
    var relation: [Relation]
}

// MARK: OSM DATA STRUCTURES

struct Relation: Codable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.id:
            return .attribute
        case CodingKeys.version:
            return .attribute
        case CodingKeys.changeset:
            return .attribute
        default:
            return .element
        }
    }
    
    let id: Int
    let version: Int
    var changeset: Int = 0
    var member: [Member]
    var tag: [Tag]
    
    enum CodingKeys: String, CodingKey {
        case id
        case version
        case changeset
        case member
        case tag
    }
}

struct Member: Equatable, Codable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.type:
            return .attribute
        case CodingKeys.ref:
            return .attribute
        case CodingKeys.role:
            return .attribute
        default:
            return .element
        }
    }
    
    let type: String
    let ref: Int
    let role: String
    
    enum CodingKeys: String, CodingKey {
        case type
        case ref
        case role
    }
}

struct Node: Equatable, Decodable, Encodable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.id:
            return .attribute
        case CodingKeys.version:
            return .attribute
        case CodingKeys.changeset:
            return .attribute
        case CodingKeys.lat:
            return .attribute
        case CodingKeys.lon:
            return .attribute
        default:
            return .element
        }
    }
    
    var id: Int
    var version: Int
    var changeset: Int = 0
    var lat: Double
    var lon: Double
    var tag: [Tag]
    enum CodingKeys: String, CodingKey {
        case id
        case version
        case changeset
        case lat
        case lon
        case tag
    }
}

struct Tag: Codable, Equatable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.k:
            return .attribute
        case CodingKeys.v:
            return .attribute
        default:
            return .element
        }
    }

    var k: String
    var v: String
    enum CodingKeys: String, CodingKey {
        case k
        case v
    }
}

struct Way: Codable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.id:
            return .attribute
        case CodingKeys.version:
            return .attribute
        case CodingKeys.changeset:
            return .attribute
        default:
            return .element
        }
    }

    let id: Int
    let version: Int
    var changeset: Int = 0
    var tag: [Tag]
    var nd: [ND]
    enum CodingKeys: String, CodingKey {
        case id
        case version
        case changeset
        case nd
        case tag
    }
}

struct ND: Equatable, Codable, DynamicNodeEncoding {
    static func nodeEncoding(for key: CodingKey) -> XMLEncoder.NodeEncoding {
        switch key {
        case CodingKeys.ref:
            return .attribute
        default:
            return .element
        }
    }

    let ref: Int
    enum CodingKeys: String, CodingKey {
        case ref
    }
}

enum UploadError: LocalizedError {
    case empty, untaggedPoint, invalidDeletion, invalidObject(Int)

    var errorDescription: String? {
        switch self {
        case .empty: return "Select at least one change."
        case .untaggedPoint: return "Add a tag to each new point before publishing."
        case .invalidDeletion: return "New objects cannot be marked for deletion."
        case .invalidObject(let id): return "Check the geometry of object \(id) before publishing."
        }
    }
}

// OSM assigns numbers independently to nodes, ways and relations.
struct OSMObjectID: Hashable {
    enum Kind: String { case node, way, relation }
    let kind: Kind
    let number: Int
}

enum OSMObjectType: String, Comparable, Codable {
    var kind: OSMObjectID.Kind {
        switch self {
        case .node: return .node
        case .way, .closedway: return .way
        case .multipolygon: return .relation
        }
    }

    var displayName: String {
        switch self {
        case .node: return "Point"
        case .way: return "Way"
        case .closedway: return "Closed way"
        case .multipolygon: return "Relation"
        }
    }

    var iconName: String { "osm_element_\(rawValue)" }

    static func < (lhs: OSMObjectType, rhs: OSMObjectType) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
    
    case node
    case way
    case closedway
    case multipolygon
}

//  A universal structure that stores all the data for conversion to Node and Way. The entire application works with it, and only before sending data to the server is encoded into the desired object, depending on the type
struct OSMAnyObject: Equatable, Codable {
    var type: OSMObjectType
    let id: Int
    var version: Int
    var changeset: Int
    let lat: Double?
    let lon: Double?
    var tag: [Tag]
    var oldTags: [String: String]
    var nd: [ND]
    var nodes: [Int: Node]
    var members: [Member]
    var vectorString: String
    var objectID: OSMObjectID { OSMObjectID(kind: type.kind, number: id) }

    var properties: [String: String] {
        Dictionary(tag.map { ($0.k, $0.v) }, uniquingKeysWith: { _, last in last })
    }

    #if canImport(GLMap)
    var vector: GLMapVectorObject? {
        guard !vectorString.isEmpty, let vectors = try? GLMapVectorObject.createVectorObjects(fromGeoJSON: vectorString),
              vectors.count > 0 else { return nil }
        return vectors[0]
    }

    init(type: OSMObjectType, id: Int, version: Int, changeset: Int, lat: Double?, lon: Double?, tag: [Tag], nd: [ND], nodes: [Int: Node], members: [Member], vector: GLMapVectorObject) {
        self.type = type
        self.id = id
        self.version = version
        self.changeset = changeset
        self.lat = lat
        self.lon = lon
        self.tag = tag
        self.nd = nd
        self.nodes = nodes
        oldTags = [:]
        for tg in tag {
            oldTags[tg.k] = tg.v
        }
        self.members = members
        vectorString = vector.asGeoJSON()
    }
    #endif
    
    func getRelation() -> Relation {
        let relation = Relation(id: id, version: version, changeset: changeset, member: members, tag: tag)
        return relation
    }
    
    func getWay() -> Way {
        let way = Way(id: id, version: version, changeset: changeset, tag: tag, nd: nd)
        return way
    }
    
    func getNode() -> Node? {
        guard let lat = lat,
              let lon = lon else { return nil }
        let node = Node(id: id, version: version, changeset: changeset, lat: lat, lon: lon, tag: tag)
        return node
    }
}

// MARK: OSM xml read structures

struct osm: Decodable, Encodable {
    var node: [Node]
    var way: [Way]
}

struct AuthSuccess: Decodable {
    let access_token: String
    let token_type: String
    let scope: String
    let created_at: Int
}

struct OSMUserInfo: Codable {
    let user: OSMUser
}

struct OSMUser: Codable {
    let id: Int
    let display_name: String
    let account_created: String
}
