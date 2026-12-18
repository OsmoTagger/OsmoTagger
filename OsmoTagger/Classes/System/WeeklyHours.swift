import Foundation

/// A recurring local week, independent of dates, time zones and the device clock.
/// Only import rules we can edit without changing the meaning of other days.
struct WeeklyHours {
    static let key = "opening_hours"
    static let days = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    static let allDays = Set(days.indices)
    static let weekdays = Set(0...4)

    struct Period: Identifiable {
        static let fullDay = Period(start: 0, end: 1440)
        let id = UUID()
        var start: Int
        var end: Int

        var overnight: Bool { end < start }
        var duration: Int { end - start + (overnight ? 1440 : 0) }
        var text: String { Self.clock(start) + "-" + Self.clock(end) }

        private static func clock(_ minutes: Int) -> String {
            String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }
    }

    struct Group: Identifiable {
        enum Kind { case timed, allDay, closed }

        let id = UUID()
        var days: Set<Int>
        var kind: Kind = .timed
        var periods = [Period(start: 540, end: 1080)]

        var activePeriods: [Period] {
            switch kind {
            case .closed: return []
            case .allDay: return [.fullDay]
            case .timed: return periods
            }
        }

        var text: String {
            if kind == .allDay && days == allDays { return "24/7" }
            let times = kind == .closed ? "off" : activePeriods.map(\.text).joined(separator: ",")
            return WeeklyHours.selector(days) + " " + times
        }

        var spillDays: Set<Int> {
            guard activePeriods.contains(where: \.overnight) else { return [] }
            return Set(days.map { ($0 + 1) % 7 })
        }

        // Split the longest period around its midpoint, leaving both times editable.
        var breakIndex: Int? {
            periods.indices.filter { !periods[$0].overnight && periods[$0].duration >= 3 }
                .max { periods[$0].duration < periods[$1].duration }
        }

        mutating func addBreak() {
            guard let index = breakIndex else { return }
            let period = periods[index]
            let length = min(60, period.duration / 3)
            let middle = period.start + (period.duration - length) / 2
            periods[index].end = middle
            periods.insert(Period(start: middle + length, end: period.end), at: index + 1)
        }
    }

    var groups: [Group] = []
    var holidaysClosed = false

    var unusedDays: Set<Int> {
        groups.reduce(Self.allDays) { $0.subtracting($1.days) }
    }

    static func selector(_ selection: Set<Int>) -> String {
        var ranges: [String] = []
        var day = 0
        while day < days.count {
            if selection.contains(day) {
                let first = day
                while day + 1 < days.count && selection.contains(day + 1) { day += 1 }
                ranges.append(day == first ? days[first] : days[first] + "-" + days[day])
            }
            day += 1
        }
        return ranges.joined(separator: ",")
    }

    var text: String {
        var value = ""
        var spill = Set<Int>()
        for group in groups {
            // A normal rule clears earlier openings on its days, including the
            // previous night's tail. An additional rule keeps that tail intact.
            if !value.isEmpty { value += spill.isDisjoint(with: group.days) ? "; " : ", " }
            value += group.text
            spill.formUnion(group.spillDays)
        }
        if holidaysClosed && !value.isEmpty { value += "; PH off" }
        return value
    }

    var issue: String? {
        var used = Set<Int>()
        var closed = Set<Int>()
        var slots = Array(repeating: [Range<Int>](), count: 7)
        for group in groups {
            if group.days.isEmpty { return "Select at least one day for each schedule." }
            if !used.isDisjoint(with: group.days) { return "Each day can belong to only one schedule." }
            used.formUnion(group.days)
            if group.kind == .closed { closed.formUnion(group.days) }
            for period in group.activePeriods {
                if period.start == period.end { return "Choose different times or select All day." }
                for day in group.days {
                    slots[day].append(period.start..<(period.overnight ? 1440 : period.end))
                    if period.overnight { slots[(day + 1) % 7].append(0..<period.end) }
                }
            }
        }
        for (day, periods) in slots.enumerated() {
            if closed.contains(day) && !periods.isEmpty {
                return "An overnight period extends into a closed day (\(Self.days[day]))."
            }
            let sorted = periods.sorted { $0.lowerBound < $1.lowerBound }
            if zip(sorted, sorted.dropFirst()).contains(where: { $0.overlaps($1) }) {
                return "Opening periods overlap on \(Self.days[day])."
            }
        }
        return nil
    }
}

extension WeeklyHours {
    static func parse(_ raw: String) -> WeeklyHours? {
        let source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if source.isEmpty { return WeeklyHours() }
        guard source.utf8.count <= 1024, !source.contains("|") else { return nil }
        // Isolate additional rules without splitting weekday or time lists.
        let normalized = source.lowercased()
            .replacingOccurrences(of: #" *([,:;-]) *"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"([0-9]),([a-z])"#, with: "$1|$2", options: .regularExpression)
        var rules = normalized.components(separatedBy: ";")
        var week = WeeklyHours()
        if rules.last == "ph off" || rules.last == "ph closed" {
            week.holidaysClosed = true
            rules.removeLast()
        }
        var spill = Set<Int>()
        for rule in rules {
            for (index, part) in rule.components(separatedBy: "|").enumerated() {
                guard let group = parseGroup(part), week.unusedDays.isSuperset(of: group.days) else { return nil }
                // A replacing rule may intentionally cut an earlier night short.
                guard index > 0 || spill.isDisjoint(with: group.days) else { return nil }
                week.groups.append(group)
                spill.formUnion(group.spillDays)
            }
        }
        guard !week.groups.isEmpty, week.issue == nil else { return nil }
        return week
    }

    private static func parseGroup(_ source: String) -> Group? {
        if source == "24/7" { return Group(days: allDays, kind: .allDay) }
        let parts = source.split(whereSeparator: \.isWhitespace)
        guard parts.count <= 2 else { return nil }
        guard let times = parts.last else { return nil }
        var selected = allDays
        if parts.count == 2 {
            selected = []
            let names = days.map { $0.lowercased() }
            for range in parts[0].components(separatedBy: ",") {
                let ends = range.components(separatedBy: "-")
                guard ends.count <= 2, let first = names.firstIndex(of: ends[0]),
                      let last = names.firstIndex(of: ends[ends.count - 1]) else { return nil }
                for day in first...(last < first ? last + 7 : last) { selected.insert(day % 7) }
            }
        }
        if times == "off" || times == "closed" { return Group(days: selected, kind: .closed) }
        var periods: [Period] = []
        for span in times.components(separatedBy: ",") {
            let pair = span.components(separatedBy: "-")
            guard pair.count == 2, let start = minutes(pair[0]), start < 1440, let end = minutes(pair[1]) else { return nil }
            periods.append(Period(start: start, end: end == 0 ? 1440 : end))
        }
        if periods.count == 1, periods[0].duration == 1440 { return Group(days: selected, kind: .allDay) }
        return Group(days: selected, periods: periods)
    }

    private static func minutes(_ value: String) -> Int? {
        let pieces = value.components(separatedBy: ":")
        guard pieces.count == 2, (1...2).contains(pieces[0].count), pieces[1].count == 2,
              pieces.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let hour = Int(pieces[0]), let minute = Int(pieces[1]), minute < 60,
              hour < 24 || (hour == 24 && minute == 0) else { return nil }
        return hour * 60 + minute
    }
}

/// Preserve the spelling, spacing and order of untouched OSM text across mode switches.
struct OpeningHoursDraft {
    let original: String
    var raw: String
    var week: WeeklyHours
    private var imported: String
    private(set) var isText: Bool

    init(_ value: String, isNew: Bool = false) {
        // A manual entry may already have a value when the user types the key.
        original = isNew ? "" : value
        raw = value
        let parsed = WeeklyHours.parse(value)
        week = parsed ?? WeeklyHours()
        imported = week.text
        isText = parsed == nil
    }

    var value: String { isText || week.text == imported ? raw : week.text }

    var issue: String? {
        if !isText, let problem = week.issue { return problem }
        if value.unicodeScalars.count > 255 { return "Shorten the tag value to 255 characters or fewer." }
        return nil
    }

    var canSave: Bool {
        value != original && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && issue == nil
    }

    mutating func showText() {
        raw = value
        isText = true
    }

    mutating func showSchedule(replacing: Bool = false) -> Bool {
        guard let parsed = WeeklyHours.parse(raw) else {
            guard replacing else { return false }
            raw = ""
            week = WeeklyHours()
            imported = ""
            isText = false
            return true
        }
        week = parsed
        imported = week.text
        isText = false
        return true
    }
}
