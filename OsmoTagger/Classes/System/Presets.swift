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

extension PresetCatalog {
    func search(_ text: String, for type: OSMObjectType) -> [(item: Item, tags: PresetTags)] {
        let parts = text.lowercased().split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let tag = parts.count == 2 ? [parts[0]: parts[1]] : [:]
        var matches = index.search(text, for: type)
        // Some object types use a combo instead of a fixed tag, e.g. building=house.
        // Carry the exact choice through to the confirmation and the saved tags.
        let exact = itemPaths[tag]
        if let exact, items[exact]?.type.contains(type) == true {
            matches.removeAll { $0 == exact }
            matches.insert(exact, at: 0)
        }
        return matches.compactMap { path in
            guard let item = items[path] else { return nil }
            return (item, PresetTags(item.elements, selection: path == exact ? tag : [:]))
        }
    }
}

// Fixed tags describe the chosen object type. Combo defaults are only hints.
struct PresetTags {
    private(set) var fixed: [String: String] = [:]
    private(set) var defaults: [String: String] = [:]
    var isEmpty: Bool { fixed.isEmpty && defaults.isEmpty }

    init(_ elements: [ItemElements], selection: [String: String] = [:]) {
        fixed = selection
        for element in elements {
            switch element {
            case let .key(key, value): fixed[key] = value
            case let .combo(key, _, _, .some(value)): defaults[key] = value
            default: break
            }
        }
    }

    func applying(to tags: [String: String]) -> [String: String] {
        var result = tags
        for (key, value) in defaults where tags[key] == nil { result[key] = value }
        result.merge(fixed) { _, value in value }
        return result
    }
}

struct RecentPresets {
    var defaults = UserDefaults.standard
    private let key = "recentPresetPaths"

    private var paths: [ItemPath] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([ItemPath].self, from: data)) ?? []
    }

    func record(_ path: ItemPath) {
        let recent = [path] + paths.filter { $0 != path }
        defaults.set(try? JSONEncoder().encode(Array(recent.prefix(12))), forKey: key)
    }

    func items(in catalog: PresetCatalog, for type: OSMObjectType) -> [Item] {
        Array(paths.compactMap { catalog.items[$0] }.filter { $0.type.contains(type) }.prefix(4))
    }
}

// Build the search strings and completions once alongside the XML catalog.
struct PresetIndex {
    private struct Entry {
        let path: ItemPath
        let types: [OSMObjectType]
        let name: String
        let tags: [String]
        let terms: String
    }

    private var entries: [Entry] = []
    private var keys: [String] = []
    private var options: [String: [String]] = [:]
    private var labels: [String: String] = [:]

    private static let synonyms = [
        "amenity=cafe": "coffee coffee shop espresso кавярня кава",
        "amenity=fuel": "petrol gas station gasoline азс запраўка",
        "amenity=pharmacy": "chemist drugstore аптэка",
        "amenity=toilets": "wc bathroom restroom прыбіральня",
        "amenity=restaurant": "dining eatery рэстаран",
        "amenity=drinking_water": "water fountain refill пітная вада",
        "amenity=parking": "car park аўтастаянка паркоўка",
        "amenity=charging_station": "ev charger electric vehicle",
        "shop=supermarket": "groceries grocery store крама супермаркет",
        "highway=bus_stop": "bus station прыпынак",
    ]

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(categories: [Category], chunks: [String: [ItemElements]]) {
        var candidates: [String: Set<String>] = [:]
        var titles: [String: Set<String>] = [:]
        var fixedKeys = Set<String>()
        func index(_ fields: [ItemElements]) {
            for field in fields {
                let key: String
                let values: [String]
                let title: String?
                switch field {
                case let .key(k, v):
                    fixedKeys.insert(k)
                    (key, values, title) = (k, [v], nil)
                case let .combo(k, text, choices, _), let .multiselect(k, choices, text):
                    (key, values, title) = (k, choices, text)
                case let .text(text, k): (key, values, title) = (k, [], text)
                case let .check(k, text, on): (key, values, title) = (k, [on ?? "yes", "no"], text)
                default: continue
                }
                candidates[key, default: []].formUnion(values.filter { !$0.isEmpty })
                if let title { titles[key, default: []].insert(title) }
            }
        }

        for key in chunks.keys.sorted() { index(chunks[key] ?? []) }
        for category in categories {
            for item in category.item + category.group.flatMap(\.item) {
                guard let path = item.path else { continue }
                index(item.elements)
                let preset = PresetTags(item.elements)
                let pairs = preset.applying(to: [:]).map { "\($0.key)=\($0.value)" }
                let aliases = pairs.compactMap { Self.synonyms[$0] }
                let name = Self.normalize(item.name)
                let terms = [item.name, path.category, path.group ?? ""] + pairs + aliases
                entries.append(Entry(path: path, types: item.type, name: name,
                                     tags: pairs.map(Self.normalize), terms: Self.normalize(terms.joined(separator: " "))))
            }
        }
        options = candidates.mapValues { $0.sorted() }
        // A field title can describe one particular use of a key (e.g. amenity).
        // Keep contextual titles inside their preset.
        for (key, variants) in titles where variants.count == 1 && !fixedKeys.contains(key) {
            labels[key] = variants.first
        }
        labels["opening_hours"] = "Opening hours"
        labels["wheelchair"] = "Wheelchair access"
        keys = candidates.keys.sorted()
    }

    func search(_ text: String, for type: OSMObjectType) -> [ItemPath] {
        let query = Self.normalize(text)
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var matches: [(rank: Int, path: ItemPath)] = []
        for entry in entries where entry.types.contains(type) {
            guard words.allSatisfy({ entry.terms.contains($0) }) else { continue }
            let rank: Int
            if entry.name == query || entry.tags.contains(query) { rank = 0 }
            else if entry.name.hasPrefix(query) { rank = 1 }
            else if entry.name.contains(query) { rank = 2 }
            else { rank = 3 }
            matches.append((rank, entry.path))
        }
        return matches.sorted { ($0.rank, $0.path) < ($1.rank, $1.path) }.map(\.path)
    }

    func title(for key: String) -> String? { labels[key] }

    func suggestKeys(_ text: String, excluding existing: [String: String]) -> [String] {
        let common = ["name", "opening_hours", "website", "phone", "wheelchair", "operator", "addr:street", "addr:housenumber"]
        return suggestions(text.isEmpty ? common : keys, matching: text, excluding: existing)
    }

    func suggestValues(_ text: String, for key: String) -> [String] {
        suggestions(options[key] ?? [], matching: text, excluding: [:])
    }

    private func suggestions(_ choices: [String], matching text: String, excluding existing: [String: String]) -> [String] {
        let query = text.lowercased()
        var prefix: [String] = [], other: [String] = []
        for choice in choices where existing[choice] == nil && choice != text {
            let value = choice.lowercased()
            if query.isEmpty || value.hasPrefix(query) { prefix.append(choice) }
            else if other.count < 8, value.contains(query) { other.append(choice) }
            if prefix.count == 8 { break }
        }
        return Array((prefix + other).prefix(8))
    }
}
