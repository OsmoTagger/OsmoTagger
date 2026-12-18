import Foundation

struct TagValues {
    private(set) var values: [String]

    init(_ raw: String?) {
        var seen = Set<String>()
        values = (raw ?? "").split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    mutating func toggle(_ value: String) {
        if values.contains(value) {
            values.removeAll { $0 == value }
        } else {
            values.append(value)
        }
    }

    var rawValue: String? { values.isEmpty ? nil : values.joined(separator: ";") }
}
