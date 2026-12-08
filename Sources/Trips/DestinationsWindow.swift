import MapKit
import SwiftUI

private struct LocationEdit: Identifiable {
    let id = UUID()
    let stop: CityStop
    let shared: Bool
    let root: URL
    let baseline: DestinationCatalog
}

struct DestinationsWindow: View {
    @Environment(TripStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var catalog = DestinationCatalog()
    @State private var readError: String?
    @State private var generation = 0
    @State private var activeID: String?
    @State private var edit: LocationEdit?
    @State private var camera = MapCameraPosition.automatic
    @State private var points: [String: CityPoint] = [:]
    @State private var unavailable: Set<String> = []
    @State private var retry = 0

    var body: some View {
        let groups = catalog.groups(for: store.trips, resolved: points)
        let active = groups.first { $0.id == activeID }
        let lookups = Set(groups.flatMap(\.stops).compactMap(catalog.location(for:)).filter { $0.coordinates == nil })
        VStack(spacing: 0) {
            if let message = store.loadError ?? readError {
                ContentUnavailableView {
                    Label("Destinations unavailable", systemImage: "map")
                } description: { Text(message) } actions: {
                    Button("Reload") { store.reload() }
                }
            } else if groups.isEmpty {
                if store.ready {
                    ContentUnavailableView("No trips yet", systemImage: "map",
                                           description: Text("Cities appear here when the archive contains a trip."))
                } else { ProgressView("Loading trips…") }
            } else {
                HSplitView {
                    List(selection: $activeID) {
                        citySection("Needs location", cities: groups.filter { $0.location == nil })
                        citySection("Confirmed", cities: groups.filter { $0.location != nil })
                    }
                    .listStyle(.sidebar).frame(minWidth: 170, idealWidth: 220, maxWidth: 330)
                    VStack(spacing: 0) {
                        map(groups)
                        if !unavailable.isDisjoint(with: lookups.map(\.pinID)) {
                            HStack {
                                Text("Some cities couldn’t be located. Retry or edit their locations.")
                                Button("Retry") { retry += 1 }
                            }.font(.callout).padding(6)
                        }
                        if let active {
                            Divider()
                            details(active)
                        }
                    }.frame(minWidth: 390)
                }
            }
        }
        .frame(minWidth: 650, maxWidth: .infinity, minHeight: 470, maxHeight: .infinity)
        .onAppear { if !store.ready && store.trips.isEmpty { store.reload() } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in store.updateToday() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.updateToday() }
        .task(id: store.revision) { await loadCatalog() }
        .task(id: Lookup(locations: lookups, retry: retry)) { await resolve(lookups) }
        .onChange(of: groups.map(\.id), initial: true) { _, ids in
            if !ids.contains(where: { $0 == activeID }) { activeID = ids.first }
        }
        .sheet(item: $edit) { item in
            CityLocationEditor(stop: item.stop, existing: item.baseline.location(for: item.stop), shared: item.shared) { place, shared, point in
                let root = item.root
                let updated = try await Task.detached {
                    try item.baseline.confirming(place, for: item.stop, shared: shared, in: root)
                }.value
                guard store.root == root else { return }
                generation += 1
                if let point { points[place.pinID] = point; unavailable.remove(place.pinID) }
                catalog = updated
                activeID = point?.pinID ?? place.pinID
                camera = .automatic
            }
        }
    }

    @ViewBuilder private func citySection(_ title: String, cities: [DestinationCity]) -> some View {
        if !cities.isEmpty {
            Section(title) {
                ForEach(cities) { city in
                    HStack {
                        Text(city.name)
                        if let location = city.location, unavailable.contains(location.pinID) {
                            Image(systemName: "exclamationmark.triangle").help("Location unavailable. Retry or edit this city.")
                        }
                        Spacer()
                        Text("\(city.visits.count)").monospacedDigit().foregroundStyle(.secondary)
                    }.contentShape(Rectangle()).tag(city.id)
                }
            }
        }
    }

    private func point(for city: DestinationCity) -> CityPoint? {
        city.location.flatMap { $0.coordinates ?? points[$0.pinID] }
    }

    private func map(_ groups: [DestinationCity]) -> some View {
        let plotted = groups.filter { point(for: $0) != nil }
        let selection = Binding<String?>(get: {
            plotted.contains { $0.id == activeID } ? activeID : nil
        }, set: { if let id = $0 { activeID = id } })
        return Map(position: $camera, selection: selection) {
            ForEach(plotted) { city in
                if let point = point(for: city) {
                    Marker(city.name, coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
                        .tint(city.visits.contains { $0.id == store.selection } ? .orange : .blue)
                        .tag(city.id)
                }
            }
        }
        .id(store.selection)
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapZoomStepper(); MapScaleView() }
        .overlay(alignment: .topLeading) {
            if !plotted.isEmpty {
                Button { camera = .automatic } label: { Label("Fit all cities", systemImage: "arrow.up.left.and.arrow.down.right") }
                    .padding(10)
            } else if groups.allSatisfy({ $0.location == nil }) {
                Text("Confirm a city to place its pin.").padding(8).background(.regularMaterial, in: .rect(cornerRadius: 6)).padding(10)
            }
        }
    }

    private func details(_ city: DestinationCity) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(city.name).font(.headline)
                Spacer()
                Button(city.location == nil ? "Confirm location…" : "Edit location…") {
                    guard let stop = city.stops.first else { return }
                    edit = LocationEdit(stop: stop, shared: catalog.tripStops[stop.trip.name.folder]?[stop.index] == nil,
                                        root: store.root, baseline: catalog)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(city.visits) { trip in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(trip.name.title).lineLimit(2)
                                Text("\(trip.name.stamp) · \(trip.phase(on: store.today).rawValue)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Show trip") { show(trip) }
                            Menu {
                                ForEach(city.stops.filter { $0.trip.id == trip.id }, id: \.index) { stop in
                                    Button("Set location for \(stop.segment)…") {
                                        edit = LocationEdit(stop: stop, shared: false, root: store.root, baseline: catalog)
                                    }
                                }
                            } label: { Image(systemName: "ellipsis") }
                            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Trip location options")
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 126)
        }.padding(12)
    }

    private func show(_ trip: Trip) {
        if !store.sections.contains(where: { $0.trips.contains { $0.id == trip.id } }) { store.query = "" }
        store.collapsed.remove(trip.phase(on: store.today))
        store.selection = trip.id
        openWindow(id: "trips")
    }

    private func loadCatalog() async {
        let root = store.root, token = generation
        do {
            let loaded = try await Task.detached { try DestinationCatalog.read(from: root) }.value
            guard !Task.isCancelled, store.root == root, token == generation else { return }
            catalog = loaded
            readError = nil
        } catch {
            guard !Task.isCancelled, store.root == root, token == generation else { return }
            readError = "Couldn’t read destinations.json. \(error.localizedDescription)"
        }
    }

    private struct Lookup: Equatable { let locations: Set<CityLocation>; let retry: Int }

    private func resolve(_ locations: Set<CityLocation>) async {
        unavailable.formIntersection(locations.map(\.pinID))
        for location in locations.sorted(by: { $0.pinID < $1.pinID }) where points[location.pinID] == nil {
            guard !Task.isCancelled else { return }
            do {
                let point = try await CitySearch.resolve(location)
                guard !Task.isCancelled else { return }
                points[location.pinID] = point
                if activeID == location.pinID { activeID = point.pinID }
                unavailable.remove(location.pinID)
            } catch {
                guard !Task.isCancelled else { return }
                unavailable.insert(location.pinID)
            }
        }
    }
}
