import Foundation
import Testing
@testable import Trips

private func withRoot(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root)
}

@Test func folderSyntax() throws {
    let example = try #require(TripName(folder: "2031-04-28,2 -- Beacon Workshop, Lantern Vale + Field review -- Day visit"))
    #expect(example.start.iso == "2031-04-28")
    #expect(example.end.iso == "2031-05-02")
    #expect(example.title == "Beacon Workshop, Lantern Vale + Field review -- Day visit")
    #expect(example.journal == "2031-04-28,2-travel-journal.md")
    #expect(TripName(folder: "2031-12-31,01 -- Bridge")?.end.iso == "2032-01-01")
    #expect(TripName(folder: "2032-02-29 -- Leap") != nil)
    for name in ["Undated -- Sample", "2031-02-29 -- Invalid", "2031-04-25,31 -- Bad day",
                 "2031-01-01,00 -- Zero", "2031-10-10 --  ", "2031-10-10,2031-09-10 -- Reversed"] {
        #expect(TripName(folder: name) == nil)
    }
}

@Test func roundTripDates() throws {
    for (from, to, stamp) in [
        ("2031-04-07", "2031-04-07", "2031-04-07"), ("2031-04-07", "2031-04-09", "2031-04-07,09"),
        ("2031-04-28", "2031-05-02", "2031-04-28,2"), ("2031-06-02", "2031-07-14", "2031-06-02,2031-07-14")
    ] {
        let n = try TripName(start: #require(Day(iso: from)), end: #require(Day(iso: to)), title: "Test")
        #expect(n.stamp == stamp)
        #expect(TripName(folder: n.folder) == n)
    }
}

@Test func creationSearchAndFiles() throws {
    try withRoot { root in
        let date = try #require(Day(iso: "2031-04-23"))
        let name = try TripName(start: date, end: date, title: "Café, Paper Quay + Field visit")
        let folder = try TripFiles.create(name, in: root)
        #expect(throws: TripError.self) { try TripFiles.create(name, in: root) }
        #expect(try TripLibrary.scan(root).count == 1)
        let trip = try #require(TripLibrary.scan(root).first)
        #expect(TripLibrary.visible([trip], query: "cafe visit", sort: .date).count == 1)
        #expect(TripLibrary.visible([trip], query: "cafe xyz", sort: .date).isEmpty)
        let journal = try TripFiles.journal(trip)
        #expect(try String(contentsOf: journal, encoding: .utf8).contains("start-date: \"2031-04-23\""))
        try "My edits".write(to: journal, atomically: true, encoding: .utf8)
        #expect(try String(contentsOf: TripFiles.journal(trip), encoding: .utf8) == "My edits")
        #expect(try String(contentsOf: TripFiles.expenses(trip), encoding: .utf8) == TripFiles.csvHeader)
        try Data().write(to: folder.appending(path: "Hotel Old.txt"))
        try Data().write(to: folder.appending(path: "Hotel Old.md~"))
        try Data().write(to: folder.appending(path: "Receipt.pdf"))
        #expect(try TripFiles.hotel("Old", trip: trip).pathExtension == "txt")
        #expect(try TripFiles.hotel("New", trip: trip).pathExtension == "md")
        let contents = try TripContents.read(trip)
        #expect(contents.hotels.count == 2)
        #expect(contents.attachments.map(\.lastPathComponent) == ["Receipt.pdf"])
        #expect(throws: TripError.self) { try TripFiles.hotel("../x", trip: trip) }
    }
}

@Test func templateAndLegacyGuard() throws {
    try withRoot { root in
        let name = try #require(TripName(folder: "2031-06-11,12 -- Quoted \"{end}\""))
        let template = "title: {title-yaml}\n# {title}\n{start} to {end}"
        try template.write(to: root.appending(path: "template-travel-journal.md"), atomically: true, encoding: .utf8)
        let folder = try TripFiles.create(name, in: root)
        let url = folder.appending(path: name.journal)
        let rendered = try String(contentsOf: url, encoding: .utf8)
        #expect(rendered.contains(#"\"{end}\""#))
        #expect(rendered.contains("2031-06-11 to 2031-06-12"))
        try FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("org"))
        let trip = try #require(TripLibrary.scan(root).first)
        #expect(throws: TripError.self) { try TripFiles.journal(trip) }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Test func datedAccountingLifecycle() throws {
    try withRoot { root in
        let name = try #require(TripName(folder: "2031-04-28,2 -- Beacon Workshop, Lantern Vale"))
        let folder = try TripFiles.create(name, in: root)
        let marker = folder.appending(path: TripClosure.filename)
        func readTrip() throws -> Trip { try #require(TripLibrary.scan(root).first) }
        let trip = try readTrip()
        let first = try #require(Day(iso: "2031-05-03"))
        let later = try #require(Day(iso: "2031-05-08"))
        #expect(trip.phase(on: name.start) == .upcoming)
        #expect(trip.phase(on: name.end) == .upcoming)
        #expect(throws: TripError.self) { try TripClosure.setClosed(true, for: trip, on: name.end) }
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        #expect(trip.phase(on: first) == .completed)
        try TripClosure.setClosed(true, for: trip, on: first)
        try TripClosure.setClosed(true, for: trip, on: later)
        #expect(try String(contentsOf: marker, encoding: .utf8) == "2031-05-03\n")
        let closed = try readTrip()
        #expect(closed.closure == .closed(first))
        #expect(closed.phase(on: later) == .closed)
        #expect(try TripContents.read(closed).attachments.isEmpty)
        try TripClosure.setClosed(false, for: closed, on: later)
        try TripClosure.setClosed(false, for: closed, on: later)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
        #expect(try readTrip().phase(on: later) == .completed)
    }
}

@Test func sectionSearchSortAndDayChange() throws {
    try withRoot { root in
        for folder in ["2031-12-31,01 -- Workshop B", "2031-12-28 -- Workshop A",
                       "2031-12-15 -- Workshop C", "2032-01-08 -- Team meeting"] {
            _ = try TripFiles.create(#require(TripName(folder: folder)), in: root)
        }
        let last = try #require(Day(iso: "2032-01-01"))
        let next = try #require(Day(iso: "2032-01-02"))
        let c = try #require(TripLibrary.scan(root).first { $0.name.title == "Workshop C" })
        try TripClosure.setClosed(true, for: c, on: last)
        let trips = try TripLibrary.scan(root)
        let grouped = TripLibrary.sections(trips, query: "work", sort: .date, on: last)
        #expect(grouped.map(\.phase) == [.upcoming, .completed, .closed])
        #expect(grouped.map { $0.trips.map(\.name.title) } == [["Workshop B"], ["Workshop A"], ["Workshop C"]])
        let updated = TripLibrary.sections(trips, query: "work", sort: .name, on: next)
        #expect(updated.map { $0.trips.map(\.name.title) } == [[], ["Workshop A", "Workshop B"], ["Workshop C"]])
    }
}

@Test func invalidMarkerLeavesArchiveBrowsable() throws {
    try withRoot { root in
        let folder = try TripFiles.create(#require(TripName(folder: "2031-12-01 -- Example")), in: root)
        let marker = folder.appending(path: TripClosure.filename)
        try Data("receipts in progress".utf8).write(to: marker)
        let trip = try #require(TripLibrary.scan(root).first)
        #expect(trip.closure == .unreadable)
        #expect(throws: TripError.self) { try TripClosure.setClosed(false, for: trip, on: Day(local: .now)) }
        #expect(try String(contentsOf: marker, encoding: .utf8) == "receipts in progress")
        try FileManager.default.removeItem(at: marker)
        try FileManager.default.createSymbolicLink(at: marker, withDestinationURL: folder.appending(path: trip.name.journal))
        #expect(TripClosure.read(in: folder) == .unreadable)
    }
}

@MainActor @Test func midnightMovesSelectionIntoCompleted() throws {
    try withRoot { root in
        let name = try #require(TripName(folder: "2031-04-28,2 -- Beacon Workshop, Lantern Vale"))
        let folder = try TripFiles.create(name, in: root)
        let store = TripStore()
        store.trips = try TripLibrary.scan(root)
        let rowID = try #require(store.trips.first?.id)
        let calendar = Calendar(identifier: .gregorian)
        let lastEvening = try #require(calendar.date(from: DateComponents(year: 2031, month: 5, day: 2, hour: 23, minute: 59)))
        let midnight = try #require(calendar.date(byAdding: .minute, value: 1, to: lastEvening))
        store.updateToday(lastEvening)
        store.selection = rowID
        store.collapsed = [.completed]
        #expect(store.selected?.phase(on: store.today) == .upcoming)
        store.updateToday(midnight)
        #expect(store.sections.map { $0.trips.count } == [0, 1, 0])
        #expect(store.selection == rowID && !store.collapsed.contains(.completed))
        #expect(TripClosure.read(in: folder) == .open)
    }
}
