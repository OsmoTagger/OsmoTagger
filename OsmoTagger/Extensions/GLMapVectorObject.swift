import GLMapCore

extension GLMapVectorObject {
    var objectID: OSMObjectID? {
        guard let rawKind = value(forKey: "@type")?.asString(),
              let kind = OSMObjectID.Kind(rawValue: rawKind),
              let rawNumber = value(forKey: "@id")?.asString(),
              let number = Int(rawNumber) else { return nil }
        return OSMObjectID(kind: kind, number: number)
    }
}
