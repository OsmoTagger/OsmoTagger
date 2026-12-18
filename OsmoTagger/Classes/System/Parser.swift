//
//  Parser.swift
//  josm parse
//
//  Created by Arkadiy on 20.03.2023.
//

import Foundation
import XMLCoder

// The app and the macOS checker use the same catalog and lookup indexes.
struct PresetCatalog {
    let categories: [Category]
    let index: PresetIndex
    let chunks: [String: [ItemElements]]
    private(set) var itemPaths: [[String: String]: ItemPath] = [:]
    private(set) var items: [ItemPath: Item] = [:]
    private(set) var names: [String: ItemPath] = [:]

    static func bundled() throws -> PresetCatalog {
        guard let url = Bundle.main.url(forResource: "defaultPresets", withExtension: "xml") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try PresetCatalog(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        func parse(_ delegate: XMLParserDelegate) throws {
            let parser = XMLParser(data: data)
            parser.delegate = delegate
            guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
        }
        let skeleton = try XMLDecoder().decode(Presets.self, from: data)
        let elements = PresetElementsParser(emptyPreset: skeleton)
        try parse(elements)
        categories = elements.preset.category
        let references = ChunkElementsParser()
        try parse(references)
        chunks = references.chunks
        guard !categories.isEmpty else { throw CocoaError(.fileReadCorruptFile) }

        index = PresetIndex(categories: categories, chunks: chunks)
        for category in categories {
            for item in category.item + category.group.flatMap(\.item) {
                guard let path = item.path else { throw CocoaError(.fileReadCorruptFile) }
                items[path] = item
                if names[item.name] == nil { names[item.name] = path }
                var tags: [String: String] = [:]
                for case let .key(key, value) in item.elements { tags[key] = value }
                if !tags.isEmpty { itemPaths[tags] = path }
            }
        }
        indexCommonValues()
    }

    private mutating func indexCommonValues() {
        let buildingValues = ["allotment_house", "bakehouse", "barn", "basilica", "boathouse", "bunker", "cabin", "carport", "cathedral", "chapel", "church", "college", "commercial", "construction", "cowshed", "digester", "farm_auxiliary", "fire_station", "garage", "garages", "gasometer", "gatehouse", "grandstand", "greenhouse", "hangar", "hospital", "industrial", "kindergarten", "kiosk", "manufacture", "monastery", "mosque", "office", "pavilion", "parking", "public", "retail", "riding_hall", "roof", "ruins", "school", "service", "shed", "silo", "sports_centre", "sports_hall", "stable", "storage_tank", "sty", "supermarket", "synagogue", "temple", "tent", "toilets", "train_station", "transformer_tower", "transportation", "university", "warehouse", "yes"]
        let buildingPath = ItemPath(category: "Man Made", group: "Man Made", item: "Building")
        for value in buildingValues {
            let dict = ["building": value]
            itemPaths[dict] = buildingPath
        }
        let residentalBuildingValues = ["residential", "apartments", "ger", "house", "hotel", "hut", "bungalow", "dormitory", "terrace", "detached", "farm", "stilt_house"]
        let residentalBuildingPath = ItemPath(category: "Man Made", group: "Man Made", item: "Residential Building")
        for value in residentalBuildingValues {
            let dict = ["building": value]
            itemPaths[dict] = residentalBuildingPath
        }
        let buildingPartValues = ["allotment_house", "bakehouse", "barn", "college", "commercial", "construction", "cowshed", "farm_auxiliary", "garage", "garages", "greenhouse", "hangar", "hospital", "industrial", "office", "parking", "retail", "riding_hall", "roof", "ruins", "school", "shed", "sports_centre", "sports_hall", "supermarket", "toilets", "transportation", "university", "warehouse", "yes"]
        let buildingPartPath = ItemPath(category: "Man Made", group: "Man Made", item: "Building part")
        for value in buildingPartValues {
            let dict = ["building:part": value]
            itemPaths[dict] = buildingPartPath
        }
        let policeValues = ["barracks", "car_pound", "checkpoint", "detention", "naval_base", "offices", "range", "storage", "training_area", "yes"]
        let policePath = ItemPath(category: "Man Made", group: "Man Made", item: "Non-public police facility")
        for value in policeValues {
            let dict = ["police": value]
            itemPaths[dict] = policePath
        }
        let entranceValues = ["main", "service", "shop", "exit", "emergency", "staircase", "home", "garage", "yes"]
        let entrancePath = ItemPath(category: "Man Made", group: "Man Made", item: "Entrance")
        for value in entranceValues {
            let dict = ["entrance": value]
            itemPaths[dict] = entrancePath
        }
        itemPaths.removeValue(forKey: ["type": "multipolygon"])
    }
}

class OSMXmlParser: NSObject {
    var objects: [OSMObjectID: Any] = [:]
    var curNode: Node?
    var curWay: Way?
    var curRelation: Relation?
}

extension OSMXmlParser: XMLParserDelegate {
    func parser(_: XMLParser, didStartElement elementName: String, namespaceURI _: String?, qualifiedName _: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "node" {
            guard let idString = attributeDict["id"],
                  let versionString = attributeDict["version"],
                  let latString = attributeDict["lat"],
                  let lonString = attributeDict["lon"],
                  let id = Int(idString),
                  let version = Int(versionString),
                  let lat = Double(latString),
                  let lon = Double(lonString) else { return }
            curNode = Node(id: id, version: version, lat: lat, lon: lon, tag: [])
            guard let changesetString = attributeDict["changeset"],
                  let changeset = Int(changesetString) else { return }
            curNode?.changeset = changeset
        }
        if elementName == "way" {
            guard let idString = attributeDict["id"],
                  let versionString = attributeDict["version"],
                  let id = Int(idString),
                  let version = Int(versionString) else { return }
            curWay = Way(id: id, version: version, tag: [], nd: [])
            guard let changesetString = attributeDict["changeset"],
                  let changeset = Int(changesetString) else { return }
            curWay?.changeset = changeset
        }
        if elementName == "relation" {
            guard let idString = attributeDict["id"],
                  let versionString = attributeDict["version"],
                  let id = Int(idString),
                  let version = Int(versionString) else { return }
            curRelation = Relation(id: id, version: version, member: [], tag: [])
            guard let changesetString = attributeDict["changeset"],
                  let changeset = Int(changesetString) else { return }
            curRelation?.changeset = changeset
        }
        if elementName == "member" {
            guard let type = attributeDict["type"],
                  let refString = attributeDict["ref"],
                  let role = attributeDict["role"],
                  let ref = Int(refString) else { return }
            let member = Member(type: type, ref: ref, role: role)
            curRelation?.member.append(member)
        }
        if elementName == "tag" {
            guard let key = attributeDict["k"],
                  let value = attributeDict["v"] else { return }
            let tag = Tag(k: key, v: value)
            if curNode != nil && curWay == nil && curRelation == nil {
                // fill node
                curNode?.tag.append(tag)
            } else if curNode == nil && curWay != nil && curRelation == nil {
                // fill way
                curWay?.tag.append(tag)
            } else if curNode == nil && curWay == nil && curRelation != nil {
                // fill relation
                curRelation?.tag.append(tag)
            }
        }
        if elementName == "nd" {
            guard let refString = attributeDict["ref"],
                  let ref = Int(refString) else { return }
            let nd = ND(ref: ref)
            curWay?.nd.append(nd)
        }
    }
    
    func parser(_: XMLParser, didEndElement: String, namespaceURI _: String?, qualifiedName _: String?) {
        if didEndElement == "node" {
            guard let node = curNode else { return }
            objects[OSMObjectID(kind: .node, number: node.id)] = node
            curNode = nil
        }
        if didEndElement == "way" {
            guard let way = curWay else { return }
            objects[OSMObjectID(kind: .way, number: way.id)] = way
            curWay = nil
        }
        if didEndElement == "relation" {
            guard let relation = curRelation else { return }
            objects[OSMObjectID(kind: .relation, number: relation.id)] = relation
            curRelation = nil
        }
    }
}

class PresetElementsParser: NSObject {
    var preset: Presets
    var item: Item = .init(name: "", icon: nil, type: [], elements: [])
    
    var lastCategory: String = ""
    var lastGroup: String?
    var itemName: String = ""
    var itemOpen = false
    
    var result: [ItemElements] = []
    
    var comboOpen = false
    var tmpCombo: Combo?

    init(emptyPreset: Presets) {
        preset = emptyPreset
        super.init()
    }
}

extension PresetElementsParser: XMLParserDelegate {
    func parser(_: XMLParser, didStartElement elementName: String, namespaceURI _: String?, qualifiedName _: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "category" {
            guard let name = attributeDict["name"] else { return }
            lastCategory = name
        }
        if elementName == "group" {
            guard let name = attributeDict["name"] else { return }
            lastGroup = name
        }
        if elementName == "item" {
            guard let name = attributeDict["name"],
                  let typeString = attributeDict["type"] else { return }
            let type = typeString.split(separator: ",").compactMap { OSMObjectType(rawValue: String($0)) }
            item = Item(name: name, icon: attributeDict["icon"]?.replacingOccurrences(of: "/", with: "+"), type: type, elements: [])
            itemName = name
            itemOpen = true
        }
        if itemOpen == true {
            switch elementName {
            case "key":
                guard let key = attributeDict["key"] else { return }
                guard let value = attributeDict["value"] else { return }
                let elem = ItemElements.key(key: key, value: value)
                result.append(elem)
            case "link":
                guard let link = attributeDict["wiki"] else { return }
                let elem = ItemElements.link(wiki: link)
                result.append(elem)
            case "text":
                guard let text = attributeDict["text"] else { return }
                guard let key = attributeDict["key"] else { return }
                let elem = ItemElements.text(text: text, key: key)
                result.append(elem)
            case "combo":
                if let string = attributeDict["values"] {
                    let values = string.components(separatedBy: attributeDict["delimiter"] ?? ",")
                    guard let key = attributeDict["key"] else { return }
                    let elem = ItemElements.combo(key: key, text: attributeDict["text"] ?? key, values: values, defaultValue: attributeDict["default"])
                    result.append(elem)
                } else {
                    comboOpen = true
                    guard let key = attributeDict["key"] else { return }
                    tmpCombo = Combo(key: key, text: attributeDict["text"] ?? key, defaultValue: attributeDict["default"], values: [], list_entry: [])
                }
            case "multiselect":
                guard let key = attributeDict["key"],
                      let valuesString = attributeDict["values"],
                      let text = attributeDict["text"] else { return }
                let values = valuesString.components(separatedBy: ";")
                let elem = ItemElements.multiselect(key: key, values: values, text: text)
                result.append(elem)
            case "list_entry":
                guard let value = attributeDict["value"] else { return }
                tmpCombo?.values.append(value)
            case "check":
                guard let key = attributeDict["key"] else { return }
                let elem = ItemElements.check(key: key, text: attributeDict["text"], valueOn: attributeDict["value_on"])
                result.append(elem)
            case "reference":
                guard let ref = attributeDict["ref"] else { return }
                let elem = ItemElements.reference(ref: ref)
                result.append(elem)
            case "preset_link":
                guard let link = attributeDict["preset_name"] else { return }
                let elem = ItemElements.presetLink(presetName: link)
                result.append(elem)
            case "label":
                guard let text = attributeDict["text"] else { return }
                let elem = ItemElements.label(text: text)
                result.append(elem)
            default:
                return
            }
        }
    }
    
    func parser(_: XMLParser, didEndElement: String, namespaceURI _: String?, qualifiedName _: String?) {
        if didEndElement == "item" {
            itemOpen = false
            item.elements = result
            let path = ItemPath(category: lastCategory, group: lastGroup, item: itemName)
            item.path = path
            result = []
            preset.updateItem(categoryName: lastCategory, groupName: lastGroup, itemName: itemName, newItem: item)
        }
        if didEndElement == "group" {
            lastGroup = nil
        }
        if didEndElement == "category" {
            lastCategory = ""
        }
        if didEndElement == "combo" && comboOpen == true {
            comboOpen = false
            if let combo = tmpCombo {
                result.append(.combo(key: combo.key, text: combo.text, values: combo.values, defaultValue: combo.defaultValue))
                tmpCombo = nil
            }
        }
    }
}

class ChunkElementsParser: NSObject {
    var chunks: [String: [ItemElements]] = [:]
    var chunkOpen = false
    var lastID = ""
    var result: [ItemElements] = []
    
    var comboOpen = false
    var tmpCombo: Combo?
}

extension ChunkElementsParser: XMLParserDelegate {
    func parser(_: XMLParser, didStartElement elementName: String, namespaceURI _: String?, qualifiedName _: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "chunk" {
            chunkOpen = true
            guard let id = attributeDict["id"] else { return }
            chunks[id] = []
            lastID = id
        }
        if chunkOpen {
            switch elementName {
            case "key":
                guard let key = attributeDict["key"] else { return }
                guard let value = attributeDict["value"] else { return }
                let elem = ItemElements.key(key: key, value: value)
                result.append(elem)
            case "combo":
                if let string = attributeDict["values"] {
                    let values = string.components(separatedBy: attributeDict["delimiter"] ?? ",")
                    guard let key = attributeDict["key"] else { return }
                    let elem = ItemElements.combo(key: key, text: attributeDict["text"] ?? key, values: values, defaultValue: attributeDict["default"])
                    result.append(elem)
                } else {
                    comboOpen = true
                    guard let key = attributeDict["key"] else { return }
                    tmpCombo = Combo(key: key, text: attributeDict["text"] ?? key, defaultValue: attributeDict["default"], values: [], list_entry: [])
                }
            case "multiselect":
                guard let key = attributeDict["key"],
                      let valuesString = attributeDict["values"],
                      let text = attributeDict["text"] else { return }
                let values = valuesString.components(separatedBy: ";")
                let elem = ItemElements.multiselect(key: key, values: values, text: text)
                result.append(elem)
            case "list_entry":
                guard let value = attributeDict["value"] else { return }
                tmpCombo?.values.append(value)
            case "check":
                guard let key = attributeDict["key"] else { return }
                guard let text = attributeDict["text"] else { return }
                let elem = ItemElements.check(key: key, text: text, valueOn: attributeDict["value_on"])
                result.append(elem)
            case "label":
                guard let text = attributeDict["text"] else { return }
                let elem = ItemElements.label(text: text)
                result.append(elem)
            case "text":
                guard let text = attributeDict["text"] else { return }
                guard let key = attributeDict["key"] else { return }
                let elem = ItemElements.text(text: text, key: key)
                result.append(elem)
            case "preset_link":
                guard let link = attributeDict["preset_name"] else { return }
                let elem = ItemElements.presetLink(presetName: link)
                result.append(elem)
            case "reference":
                guard let ref = attributeDict["ref"] else { return }
                let elem = ItemElements.reference(ref: ref)
                result.append(elem)
            default:
                return
            }
        } else {
            return
        }
    }
    
    func parser(_: XMLParser, didEndElement: String, namespaceURI _: String?, qualifiedName _: String?) {
        if didEndElement == "chunk" {
            chunkOpen = false
            chunks[lastID] = result
            result = []
        }
        if didEndElement == "combo" && comboOpen == true {
            comboOpen = false
            if let combo = tmpCombo {
                result.append(.combo(key: combo.key, text: combo.text, values: combo.values, defaultValue: combo.defaultValue))
                tmpCombo = nil
            }
        }
    }
}
