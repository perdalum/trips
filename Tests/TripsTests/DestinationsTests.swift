import Foundation
import Testing
@testable import Trips

private let quay = CityLocation(name: "Paper Quay", coordinates: CityPoint(latitude: 52.3, longitude: 4.8))
private let vale = CityLocation(name: "Lantern Vale", placeID: "synthetic-vale")
private let solo = "2031-04-04 -- Map review, Paper Quay"
private let multi = "2031-04-07,09 -- Site visit, Hall, PAPER  QUAY + Field review, Lantern Vale"

private func visit(_ folder: String) throws -> Trip {
    let name = try #require(TripName(folder: folder))
    return Trip(url: URL(fileURLWithPath: "/sample").appending(path: folder), name: name, modified: .distantPast, closure: .open)
}

private func sampleArchive(_ body: (URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(root)
}

@Test func repeatedCitiesAndMultiStopVisits() throws {
    let trips = try [visit(solo), visit(multi), visit("2031-06-08 -- Check, Paper Quay + Return, Paper Quay")]
    let unconfirmed = DestinationCatalog().groups(for: trips)
    #expect(unconfirmed.count == 2)
    #expect(unconfirmed.allSatisfy { $0.location == nil })
    let catalog = DestinationCatalog(cities: ["paper quay": quay, "lantern vale": vale])
    let groups = catalog.groups(for: trips)
    #expect(groups.count == 2)
    let paper = try #require(groups.first { $0.id == quay.pinID })
    #expect(paper.visits.map(\.name.folder) == [trips[2].name.folder, multi, solo])
    #expect(paper.stops.count == 4)
    #expect(groups.first { $0.id == vale.pinID }?.visits == [trips[1]])
}

@Test func missingCityAndSameNamedPlaces() throws {
    let other = CityLocation(name: "Paper Quay East", coordinates: CityPoint(latitude: 41, longitude: 8))
    let trip = try visit("2031-04-08 -- Inspection + Workshop, Paper Quay + Survey, Lantern Port")
    let otherTrip = try visit(solo)
    let stops = CityStop.stops(for: trip)
    #expect(stops.map(\.cityKey) == [nil, "paper quay", "lantern port"])
    #expect(DestinationCatalog().groups(for: [trip, otherTrip]).filter { $0.name == "Inspection" }.count == 1)
    try sampleArchive { root in
        let blank = try DestinationCatalog.read(from: root)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: "destinations.json").path))
        #expect(throws: TripError.self) { try blank.confirming(quay, for: stops[0], shared: true, in: root) }
        let shared = try blank.confirming(quay, for: stops[1], shared: true, in: root)
        var catalog = try shared.confirming(other, for: stops[1], shared: false, in: root)
        catalog = try catalog.confirming(quay, for: stops[0], shared: false, in: root)
        catalog = try catalog.confirming(quay, for: stops[2], shared: true, in: root)
        #expect(try DestinationCatalog.read(from: root) == catalog)
        let groups = catalog.groups(for: [trip, otherTrip])
        #expect(groups.count == 2)
        #expect(groups.first { $0.id == quay.pinID }?.visits.count == 2)
        #expect(groups.first { $0.id == other.pinID }?.visits == [trip])
        let unified = try catalog.confirming(quay, for: stops[1], shared: true, in: root)
        #expect(unified.groups(for: [trip, otherTrip]).count == 1)
    }
}

@Test func simultaneousArchiveEditsAndInvalidData() throws {
    let stops = CityStop.stops(for: try visit(multi))
    let blank = DestinationCatalog()
    try sampleArchive { root in
        _ = try blank.confirming(quay, for: stops[0], shared: true, in: root)
        let merged = try blank.confirming(vale, for: stops[1], shared: true, in: root)
        #expect(merged.cities.count == 2)
        #expect(throws: TripError.self) { try blank.confirming(vale, for: stops[0], shared: true, in: root) }
        #expect(try DestinationCatalog.read(from: root) == merged)
        let file = root.appending(path: "destinations.json")
        let bytes = Data("invalid JSON".utf8)
        try bytes.write(to: file)
        #expect(throws: (any Error).self) { try merged.confirming(quay, for: stops[1], shared: true, in: root) }
        #expect(try Data(contentsOf: file) == bytes)
        #expect(!CityLocation(name: "", placeID: "empty-label").isValid)
        #expect(!CityLocation(name: "Mixed", placeID: "both", coordinates: quay.coordinates).isValid)
        #expect(!CityPoint(latitude: 42, longitude: 190).isValid)
    }
}

@Test func searchMatchesRetainCityIdentityAcrossAliases() throws {
    let point = try #require(quay.coordinates)
    let fingerprint = ConfirmedCitySearch.fingerprint(for: point, countryCode: "XX")
    let search = ConfirmedCitySearch(query: "Paper Quay, North Coast", fingerprint: fingerprint)
    #expect(search.isValid)
    #expect(fingerprint == ConfirmedCitySearch.fingerprint(for: point, countryCode: "xx"))
    #expect(fingerprint != ConfirmedCitySearch.fingerprint(for: CityPoint(latitude: 51, longitude: 4), countryCode: "XX"))
    let location = CityLocation(name: "Paper Quay", search: search)
    let alias = CityLocation(name: "Quay", search: ConfirmedCitySearch(query: "Quay", fingerprint: fingerprint))
    #expect(location.pinID == alias.pinID)
    let trips = try [visit(solo), visit("2031-04-05 -- Survey, Quay")]
    let catalog = DestinationCatalog(cities: ["paper quay": location, "quay": quay])
    let restored = try JSONDecoder().decode(DestinationCatalog.self, from: JSONEncoder().encode(catalog))
    #expect(restored == catalog)
    let cities = restored.groups(for: trips, resolved: [location.pinID: point])
    #expect(cities.count == 1)
    #expect(cities.first?.visits.count == 2)
}
