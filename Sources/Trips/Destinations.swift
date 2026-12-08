import Foundation
import CryptoKit

struct CityPoint: Codable, Hashable {
    let latitude: Double
    let longitude: Double

    var pinID: String { "point:\(latitude == 0 ? 0 : latitude),\(longitude == 0 ? 0 : longitude)" }
    var isValid: Bool { (-90...90).contains(latitude) && (-180...180).contains(longitude) }
}

struct ConfirmedCitySearch: Codable, Hashable {
    let query: String
    let fingerprint: String

    // A one-way comparison value lets us recognize the selected result after a
    // search is repeated, even if the order or the system language changes.
    static func fingerprint(for point: CityPoint, countryCode: String?) -> String {
        let lat = Int((point.latitude * 1000).rounded())
        let lon = Int((point.longitude * 1000).rounded())
        let key = "\(countryCode?.uppercased() ?? "")|\(lat)|\(lon)"
        return SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var isValid: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            fingerprint.wholeMatch(of: /[0-9a-f]{64}/) != nil
    }
}

/// Store the user’s search text for cities that MapKit returns without a Place ID.
struct CityLocation: Codable, Hashable {
    let name: String
    var placeID: String?
    var coordinates: CityPoint?
    var search: ConfirmedCitySearch?

    var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if let search { return search.isValid && placeID == nil && coordinates == nil }
        if let placeID { return !placeID.isEmpty && coordinates == nil }
        return coordinates?.isValid == true
    }

    var pinID: String {
        if let placeID { return "apple:" + placeID }
        if let search { return "search:" + search.fingerprint }
        if let coordinates { return coordinates.pinID }
        return "invalid"
    }
}

struct CityStop: Hashable {
    let trip: Trip
    let index: Int
    let segment: String
    let city: String?

    var cityKey: String? {
        city?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .precomposedStringWithCanonicalMapping.lowercased()
    }

    static func stops(for trip: Trip) -> [Self] {
        trip.name.title.components(separatedBy: " + ").enumerated().map { index, segment in
            let last = segment.lastIndex(of: ",").map {
                String(segment[segment.index(after: $0)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return Self(trip: trip, index: index, segment: segment, city: last?.isEmpty == false ? last : nil)
        }
    }
}

struct DestinationCity: Identifiable {
    let id: String
    let name: String
    let location: CityLocation?
    var stops: [CityStop]

    var visits: [Trip] {
        var seen = Set<URL>()
        return stops.map(\.trip).filter { seen.insert($0.id).inserted }
    }
}

struct DestinationCatalog: Codable, Equatable {
    var cities: [String: CityLocation] = [:]
    var tripStops: [String: [Int: CityLocation]] = [:]

    func location(for stop: CityStop) -> CityLocation? {
        tripStops[stop.trip.name.folder]?[stop.index] ?? stop.cityKey.flatMap { cities[$0] }
    }

    func groups(for trips: [Trip], resolved: [String: CityPoint] = [:]) -> [DestinationCity] {
        var groups: [String: DestinationCity] = [:]
        for trip in TripLibrary.visible(trips, query: "", sort: .date) {
            for stop in CityStop.stops(for: trip) {
                let place = location(for: stop)
                let pin = place.map { resolved[$0.pinID]?.pinID ?? $0.pinID }
                let key = pin ?? stop.cityKey.map { "city:" + $0 } ?? "stop:\(stop.index):\(trip.name.folder)"
                let name = place?.name ?? stop.city ?? stop.segment
                groups[key, default: DestinationCity(id: key, name: name, location: place, stops: [])].stops.append(stop)
            }
        }
        return groups.values.sorted {
            let comparison = $0.name.localizedStandardCompare($1.name)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }

    static func read(from root: URL) throws -> Self {
        let url = root.appending(path: "destinations.json")
        guard let type = try TripFiles.type(url) else { return Self() }
        guard type == S_IFREG else { throw TripError("Expected a regular destinations.json file.") }
        let catalog = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard catalog.cities.values.allSatisfy(\.isValid),
              catalog.tripStops.values.allSatisfy({ $0.keys.allSatisfy { $0 >= 0 } && $0.values.allSatisfy(\.isValid) }) else {
            throw TripError("A location in destinations.json has an invalid name or location source.")
        }
        return catalog
    }

    /// Merge unrelated edits from disk. Refuse a stale edit to the same mapping.
    func confirming(_ place: CityLocation, for stop: CityStop, shared: Bool, in root: URL) throws -> Self {
        guard place.isValid, !shared || stop.cityKey != nil else { throw TripError("Choose a valid city location.") }
        let url = root.appending(path: "destinations.json")
        var coordinationError: NSError?
        var written: Result<Self, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { target in
            written = Result {
                var latest = try Self.read(from: target.deletingLastPathComponent())
                let folder = stop.trip.name.folder
                guard latest.tripStops[folder]?[stop.index] == tripStops[folder]?[stop.index],
                      latest.location(for: stop) == location(for: stop),
                      !shared || stop.cityKey.map({ latest.cities[$0] == cities[$0] }) == true else {
                    throw TripError("This location changed on disk. Reload Destinations and try again.")
                }
                if shared, let key = stop.cityKey {
                    latest.cities[key] = place
                    latest.tripStops[folder]?[stop.index] = nil
                    if latest.tripStops[folder]?.isEmpty == true { latest.tripStops[folder] = nil }
                } else {
                    latest.tripStops[folder, default: [:]][stop.index] = place
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                var data = try encoder.encode(latest)
                data.append(0x0a)
                try data.write(to: target, options: .atomic)
                return latest
            }
        }
        if let coordinationError { throw coordinationError }
        guard let written else { throw TripError("The archive could not be updated.") }
        return try written.get()
    }
}
