import MapKit

enum CitySearch {
    static func matches(_ text: String) async throws -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = .address
        request.addressFilter = MKAddressFilter(including: .locality)
        return try await MKLocalSearch(request: request).start().mapItems
    }

    static func point(of item: MKMapItem) -> CityPoint {
        let coordinate = item.placemark.coordinate
        return CityPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    static func fingerprint(of item: MKMapItem) -> String {
        ConfirmedCitySearch.fingerprint(for: point(of: item), countryCode: item.placemark.isoCountryCode)
    }

    static func resolve(_ location: CityLocation) async throws -> CityPoint {
        let item: MKMapItem
        if let id = location.placeID, let identifier = MKMapItem.Identifier(rawValue: id) {
            item = try await MKMapItemRequest(mapItemIdentifier: identifier).mapItem
        } else if let query = location.search {
            let results = try await matches(query.query)
            guard let match = results.first(where: { fingerprint(of: $0) == query.fingerprint }) else {
                throw TripError("The saved search no longer returns the confirmed city.")
            }
            item = match
        } else { throw TripError("The city has no saved search or Place ID.") }
        return point(of: item)
    }
}
