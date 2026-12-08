import SwiftUI

struct Browser: View {
    @Environment(TripStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @FocusState private var searchFocused: Bool
    @FocusState private var listFocused: Bool

    var body: some View {
        @Bindable var store = store
        let sections = store.sections
        let matchCount = sections.reduce(0) { $0 + $1.trips.count }
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search trips", text: $store.query)
                    .textFieldStyle(.plain).focused($searchFocused)
                    .onSubmit { store.openSelection() }
                if !store.query.isEmpty {
                    Button { store.query = ""; searchFocused = true } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).help("Clear search")
                }
                Picker("Sort", selection: $store.sort) {
                    ForEach(TripSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 155)
                Button { store.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .labelStyle(.iconOnly).help("Reload trips (⌘R)")
                Button { openWindow(id: "destinations") } label: { Label("Destinations", systemImage: "map") }
                Button { store.sheet = .trip } label: { Label("New Trip", systemImage: "plus") }
                    .disabled(!store.ready)
            }.padding(.horizontal, 14).padding(.vertical, 10).background(.bar)
            Divider()
            if let message = store.loadError {
                ContentUnavailableView {
                    Label("Trips folder unavailable", systemImage: "folder.badge.questionmark")
                } description: { Text(message) } actions: {
                    Button("Choose Folder…") { store.chooseRoot() }
                    Button("Try Again") { store.reload() }
                }
            } else if !store.ready && store.trips.isEmpty {
                ProgressView("Loading trips…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if matchCount == 0 {
                if store.query.isEmpty {
                    ContentUnavailableView { Label("No trips yet", systemImage: "map") } actions: {
                        Button("New Trip…") { store.sheet = .trip }
                    }
                } else { ContentUnavailableView.search(text: store.query) }
            } else {
                HSplitView {
                    List(selection: $store.selection) {
                        ForEach(sections) { section in
                            Section(isExpanded: expansion(for: section.phase)) {
                                ForEach(section.trips) { trip in tripRow(trip) }
                            } header: {
                                Label {
                                    Text("\(section.phase.rawValue) (\(section.trips.count))")
                                } icon: {
                                    Image(systemName: section.phase.symbol)
                                        .foregroundStyle(sectionColor(section.phase))
                                }
                            }
                        }
                    }
                    .listStyle(.sidebar).focused($listFocused)
                    // The native list handles single-click selection and double-click opening together.
                    .contextMenu(forSelectionType: URL.self) { _ in
                        EmptyView()
                    } primaryAction: { urls in
                        if let url = urls.first { store.open(url) }
                    }
                    .onKeyPress(.return) { store.openSelection(); return .handled }
                    .frame(minWidth: 235, idealWidth: 320, maxWidth: 435)
                    if let trip = store.selected {
                        TripDetail(trip: trip).id(trip.id).frame(minWidth: 355)
                    } else { ContentUnavailableView("Select a trip", systemImage: "map").frame(minWidth: 355) }
                }
            }
            Divider()
            HStack {
                Text(store.root.path.replacingOccurrences(of: NSHomeDirectory() + "/", with: "~/"))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("\(matchCount) of \(store.trips.count) trips").monospacedDigit()
            }.padding(.horizontal, 14).padding(.vertical, 6).font(.caption).foregroundStyle(.secondary)
        }
        .frame(minWidth: 680, minHeight: 450)
        .onAppear { store.reload(); searchFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in store.updateToday() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in store.updateToday() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in store.updateToday() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.updateToday() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in store.updateToday() }
        .onExitCommand { store.query = ""; searchFocused = true }
        .onChange(of: store.focusSearch) { searchFocused = true }
        .onChange(of: store.focusList) { listFocused = true }
        .sheet(item: $store.sheet) { sheet in
            if sheet == .trip { NewTripView(root: store.root) { url in
                store.sheet = nil
                store.query = ""
                store.reload(selecting: url)
            } } else if let trip = store.selected {
                AddHotelView(trip: trip) { url in
                    store.sheet = nil
                    store.revision += 1
                    store.open(url)
                }
            }
        }
        .alert("Trips", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }

    private func expansion(for phase: TripPhase) -> Binding<Bool> {
        Binding(get: { !store.collapsed.contains(phase) }, set: { expanded in
            if expanded { store.collapsed.remove(phase) } else { store.collapsed.insert(phase) }
        })
    }

    private func sectionColor(_ phase: TripPhase) -> Color {
        switch phase {
        case .upcoming: .blue
        case .completed: .orange
        case .closed: .green
        }
    }

    private func tripRow(_ trip: Trip) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(trip.name.stamp).monospacedDigit()
                if trip.phase(on: store.today) == .upcoming && trip.name.start <= store.today {
                    Text("Under way")
                }
            }.font(.caption).foregroundStyle(.secondary)
            Text(trip.name.title).lineLimit(3)
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .tag(trip.id)
    }
}

struct TripDetail: View {
    @Environment(TripStore.self) private var store
    let trip: Trip
    @State private var contents: TripContents?
    @State private var readError: String?
    @State private var total: String?
    @State private var calculating = false
    @State private var calculationID = UUID()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(trip.name.stamp, systemImage: "calendar").font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Text(trip.name.title).font(.title2.weight(.semibold)).textSelection(.enabled)
                }
                HStack {
                    Button { store.open(trip.url) } label: { Label("Finder", systemImage: "folder") }
                    Button { store.terminal() } label: { Label("Terminal", systemImage: "apple.terminal") }
                    Button { store.openJournal() } label: { Label("Journal", systemImage: "book") }
                }
                Divider()
                HStack {
                    Button { store.openExpenses() } label: { Label("Expenses", systemImage: "tablecells") }
                    if trip.closure != .unreadable && trip.phase(on: store.today) != .upcoming {
                        let close = trip.phase(on: store.today) == .completed
                        Button(close ? "Close trip" : "Reopen trip") {
                            Task { await store.setClosed(close, for: trip) }
                        }.disabled(!store.ready || store.changingAccounting)
                    }
                    Button(calculating ? "Calculating…" : "Calculate total") { calculate() }
                        .disabled(contents?.hasExpenses != true || calculating)
                }
                switch trip.closure {
                case .closed(let day):
                    Label("Accounting completed on \(day.formatted)", systemImage: TripPhase.closed.symbol)
                        .foregroundStyle(.secondary)
                case .open:
                    if trip.phase(on: store.today) == .completed {
                        Label("Accounting pending", systemImage: TripPhase.completed.symbol).foregroundStyle(.secondary)
                    }
                case .unreadable:
                    Label("Check .trips-closed in the trip folder. The closing date could not be read.",
                          systemImage: "exclamationmark.triangle")
                }
                if let total { LabeledContent("Expense total", value: total).monospacedDigit() }
                if let readError { Text(readError).foregroundStyle(.red) }
                if let contents {
                    Divider()
                    HStack {
                        Text("Hotels").font(.headline)
                        Spacer()
                        Button { store.sheet = .hotel } label: { Label("Add Hotel", systemImage: "plus") }
                            .controlSize(.small)
                    }
                    if contents.hotels.isEmpty { Text("No hotel notes").foregroundStyle(.secondary) }
                    ForEach(contents.hotels, id: \.self) { url in
                        fileButton(url, icon: "bed.double", label: url.deletingPathExtension().lastPathComponent)
                    }
                    Divider()
                    Text("Receipts, plans and other files").font(.headline)
                    if contents.attachments.isEmpty { Text("No attachments").foregroundStyle(.secondary) }
                    ForEach(contents.attachments, id: \.self) { url in
                        fileButton(url, icon: url.hasDirectoryPath ? "folder" : "doc", label: url.lastPathComponent)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
        }
        .task(id: store.revision) {
            readError = nil
            total = nil
            calculationID = UUID()
            calculating = false
            do {
                let info = try await Task.detached { [trip] in try TripContents.read(trip) }.value
                try Task.checkCancellation()
                contents = info
            } catch {
                if !Task.isCancelled { readError = error.localizedDescription; contents = nil }
            }
        }
    }

    private func fileButton(_ url: URL, icon: String, label: String) -> some View {
        Button { store.open(url) } label: {
            Label(label, systemImage: icon).multilineTextAlignment(.leading)
        }.buttonStyle(.link)
    }

    private func calculate() {
        let id = UUID()
        calculationID = id
        calculating = true
        total = nil
        Task {
            do {
                let result = try await Task.detached { [trip] in try ExpenseCalculator.total(trip) }.value
                if calculationID == id { total = result }
            } catch {
                if calculationID == id, store.selection == trip.id { store.error = error.localizedDescription }
            }
            if calculationID == id { calculating = false }
        }
    }
}

struct NewTripView: View {
    @Environment(\.dismiss) private var dismiss
    let root: URL
    let created: (URL) -> Void
    @State private var start = Date.now
    @State private var end = Date.now
    @State private var title = ""
    @State private var error: String?
    private var name: TripName? { try? TripName(start: Day(local: start), end: Day(local: end), title: title) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("New Trip").font(.title2.bold())
            TextField("Event, venue, city", text: $title).accessibilityLabel("Trip description")
            DatePicker("Start date", selection: $start, displayedComponents: .date)
            DatePicker("End date", selection: $end, in: Calendar.current.startOfDay(for: start)..., displayedComponents: .date)
            if let name { Text(name.folder).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create Trip") {
                    do { if let name { created(try TripFiles.create(name, in: root)) } }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(name == nil)
            }
        }
        .onChange(of: start) { old, new in
            if Calendar.current.isDate(old, inSameDayAs: end) || Day(local: end) < Day(local: new) { end = new }
        }
        .padding(22).frame(width: 430)
    }
}

struct AddHotelView: View {
    @Environment(\.dismiss) private var dismiss
    let trip: Trip
    let created: (URL) -> Void
    @State private var name = ""
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Add Hotel").font(.title2.bold())
            TextField("Hotel name", text: $name)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open Note") {
                    do { created(try TripFiles.hotel(name, trip: trip)) }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width: 360)
    }
}
