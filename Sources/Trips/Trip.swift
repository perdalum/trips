import Foundation

struct TripError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// All date arithmetic is on civil days. The picker supplies local components.
struct Day: Hashable, Comparable {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    let year: Int
    let month: Int
    let day: Int
    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var formatted: String {
        let calendar = Self.calendar
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, calendar: calendar, timeZone: calendar.timeZone))
    }

    init?(_ year: Int, _ month: Int, _ day: Int) {
        let c = Self.calendar
        let parts = DateComponents(year: year, month: month, day: day)
        guard (1...9999).contains(year), let date = c.date(from: parts),
              c.dateComponents([.year, .month, .day], from: date) == parts else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    init?(iso: String) {
        guard let m = iso.wholeMatch(of: /([0-9]{4})-([0-9]{2})-([0-9]{2})/) else { return nil }
        self.init(Int(m.1)!, Int(m.2)!, Int(m.3)!)
    }

    init(local date: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        year = c.year!
        month = c.month!
        day = c.day!
    }

    func ending(on number: Int) -> Day? {
        if number >= day { return Day(year, month, number) }
        return month == 12 ? Day(year + 1, 1, number) : Day(year, month + 1, number)
    }

    static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

struct TripName: Hashable {
    let stamp: String
    let start: Day
    let end: Day
    let title: String
    var folder: String { "\(stamp) -- \(title)" }
    var journal: String { "\(stamp)-travel-journal.md" }

    init?(folder: String) {
        guard let sep = folder.range(of: " -- ") else { return nil }
        let title = String(folder[sep.upperBound...])
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let stamp = String(folder[..<sep.lowerBound])
        let parts = stamp.components(separatedBy: ",")
        guard parts.count <= 2, let start = Day(iso: parts[0]) else { return nil }
        var end = start
        if parts.count == 2 {
            let suffix = parts[1]
            if let full = Day(iso: suffix) { end = full }
            else if suffix.wholeMatch(of: /[0-9]{1,2}/) != nil, let n = Int(suffix),
                    let compact = start.ending(on: n) { end = compact }
            else { return nil }
        }
        guard end >= start else { return nil }
        self.start = start
        self.end = end
        self.title = title
        self.stamp = stamp
    }

    init(start: Day, end: Day, title: String) throws {
        self.title = try TripFiles.component(title, label: "trip description")
        guard end >= start else { throw TripError("The end date must be on or after the start date.") }
        self.start = start
        self.end = end
        if start == end { stamp = start.iso }
        else if start.ending(on: end.day) == end {
            let day = start.month == end.month ? String(format: "%02d", end.day) : String(end.day)
            stamp = "\(start.iso),\(day)"
        } else { stamp = "\(start.iso),\(end.iso)" }
    }
}

struct Trip: Identifiable, Hashable {
    let url: URL
    let name: TripName
    let modified: Date
    let closure: TripClosure
    var id: URL { url }

    func phase(on day: Day) -> TripPhase {
        if case .closed = closure { return .closed }
        return name.end < day ? .completed : .upcoming
    }
}

enum TripSort: String, CaseIterable {
    case date = "Trip date", name = "Name", modified = "Modified"
}

enum TripLibrary {
    static let defaultRoot = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Documents/Trips", directoryHint: .isDirectory)

    static func scan(_ root: URL) throws -> [Trip] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles]).compactMap { url in
            guard let name = TripName(folder: url.lastPathComponent) else { return nil }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isDirectory == true, values.isSymbolicLink != true else { return nil }
            return Trip(url: url, name: name, modified: values.contentModificationDate ?? .distantPast,
                        closure: TripClosure.read(in: url))
        }
    }

    static func sections(_ trips: [Trip], query: String, sort: TripSort, on day: Day) -> [TripSection] {
        let visible = visible(trips, query: query, sort: sort)
        let groups = Dictionary(grouping: visible) { $0.phase(on: day) }
        return TripPhase.allCases.map { TripSection(phase: $0, trips: groups[$0] ?? []) }
    }

    static func visible(_ trips: [Trip], query: String, sort: TripSort) -> [Trip] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        return trips.filter { trip in
            terms.allSatisfy { term in trip.name.folder.localizedStandardContains(String(term)) }
        }.sorted { lhs, rhs in
            if sort == .date && lhs.name.start != rhs.name.start { return lhs.name.start > rhs.name.start }
            if sort == .modified && lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            if sort == .name && lhs.name.title != rhs.name.title {
                let order = lhs.name.title.localizedStandardCompare(rhs.name.title)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return lhs.name.folder.localizedStandardCompare(rhs.name.folder) == .orderedAscending
        }
    }
}

struct TripContents {
    let hotels: [URL]
    let attachments: [URL]
    let hasExpenses: Bool
    static func read(_ trip: Trip) throws -> Self {
        let entries = try FileManager.default.contentsOfDirectory(at: trip.url, includingPropertiesForKeys: [.isRegularFileKey],
                                                                 options: [.skipsHiddenFiles])
            .filter { !$0.lastPathComponent.hasSuffix("~") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var hotels: [URL] = []
        var attachments: [URL] = []
        var hasExpenses = false
        for url in entries {
            let name = url.lastPathComponent
            if name == "expenses.csv" { hasExpenses = true }
            else if name == trip.name.journal { continue }
            else if name.hasPrefix("Hotel "), ["md", "txt"].contains(url.pathExtension.lowercased()),
                    try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true { hotels.append(url) }
            else { attachments.append(url) }
        }
        return TripContents(hotels: hotels, attachments: attachments, hasExpenses: hasExpenses)
    }
}
