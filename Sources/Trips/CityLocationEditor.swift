import MapKit
import SwiftUI

struct CityLocationEditor: View {
    @Environment(\.dismiss) private var dismiss
    let stop: CityStop
    let save: (CityLocation, Bool, CityPoint?) async throws -> Void
    @State private var shared: Bool
    @State private var name: String
    @State private var query: String
    @State private var manual: Bool
    @State private var latitude: String
    @State private var longitude: String
    @State private var results: [MKMapItem] = []
    @State private var selectedIndex: Int?
    @State private var searching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var saving = false
    @State private var message: String?

    init(stop: CityStop, existing: CityLocation?, shared: Bool,
         save: @escaping (CityLocation, Bool, CityPoint?) async throws -> Void) {
        self.stop = stop
        self.save = save
        let label = existing?.name ?? stop.city ?? ""
        _name = State(initialValue: label)
        _query = State(initialValue: existing?.search?.query ?? label)
        _shared = State(initialValue: shared && stop.cityKey != nil)
        _manual = State(initialValue: existing?.coordinates != nil)
        _latitude = State(initialValue: existing?.coordinates.map { String($0.latitude) } ?? "")
        _longitude = State(initialValue: existing?.coordinates.map { String($0.longitude) } ?? "")
    }

    private var choice: (CityLocation, CityPoint?)? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return nil }
        if manual {
            guard let lat = Double(latitude.replacingOccurrences(of: ",", with: ".")),
                  let lon = Double(longitude.replacingOccurrences(of: ",", with: ".")) else { return nil }
            let point = CityPoint(latitude: lat, longitude: lon)
            guard point.isValid else { return nil }
            return (CityLocation(name: label, coordinates: point), nil)
        }
        guard let index = selectedIndex, results.indices.contains(index) else { return nil }
        let item = results[index]
        let place: CityLocation
        if let id = item.identifier?.rawValue {
            place = CityLocation(name: label, placeID: id)
        } else {
            let match = ConfirmedCitySearch(query: query.trimmingCharacters(in: .whitespacesAndNewlines),
                                            fingerprint: CitySearch.fingerprint(of: item))
            place = CityLocation(name: label, search: match)
        }
        return (place, CitySearch.point(of: item))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Confirm city location").font(.title2.bold())
            Text(stop.segment).font(.subheadline).foregroundStyle(.secondary)
            TextField("City label", text: $name)
            Picker("Location source", selection: $manual) {
                Text("Apple Maps").tag(false)
                Text("Enter coordinates").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if manual {
                HStack {
                    TextField("Latitude (−90 to 90)", text: $latitude)
                    TextField("Longitude (−180 to 180)", text: $longitude)
                }
            } else {
                HStack {
                    TextField("City and country", text: $query).onSubmit { search() }
                    Button(searching ? "Searching…" : "Search") { search() }.disabled(query.isEmpty || searching)
                }
                if !results.isEmpty {
                    List(selection: $selectedIndex) {
                        ForEach(results.indices, id: \.self) { index in
                            let item = results[index]
                            VStack(alignment: .leading) {
                                Text(item.name ?? query)
                                Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
                            }.tag(index)
                        }
                    }.frame(height: 130)
                }
            }
            if let city = stop.city {
                Toggle("Use for all trips with “\(city)”", isOn: $shared)
            }
            if let message { Text(message).foregroundStyle(.secondary).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Confirm location") {
                    guard let (place, point) = choice else { return }
                    saving = true
                    Task {
                        do { try await save(place, shared, point); dismiss() }
                        catch { message = error.localizedDescription }
                        saving = false
                    }
                }.keyboardShortcut(.defaultAction).disabled(choice == nil)
            }
        }
        .padding(22).frame(width: 440).disabled(saving)
        .onChange(of: query) { cancelSearch() }
        .onChange(of: manual) { cancelSearch() }
        .onDisappear { searchTask?.cancel() }
    }

    private func cancelSearch() {
        searchTask?.cancel()
        results = []
        selectedIndex = nil
        message = nil
        searching = false
    }

    private func search() {
        cancelSearch()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        searchTask = Task {
            do {
                let matches = try await CitySearch.matches(text)
                guard !Task.isCancelled else { return }
                results = matches
                if results.isEmpty { message = "No city match. Try adding a country or enter coordinates." }
                if results.count == 1 { selectedIndex = 0 }
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { name = text }
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
            }
            searching = false
        }
    }
}
