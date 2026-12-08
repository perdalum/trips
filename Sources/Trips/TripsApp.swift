import SwiftUI
import AppKit

@MainActor enum SettingsRoot {
    static let defaults = Bundle.main.bundleIdentifier == "local.tripsbrowser"
        ? UserDefaults.standard : UserDefaults(suiteName: "local.tripsbrowser")!
    static var saved: URL {
        defaults.string(forKey: "tripArchivePath").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? TripLibrary.defaultRoot
    }
    static func override(_ args: [String]) -> URL? {
        guard let i = args.firstIndex(of: "--root"), args.indices.contains(i+1) else { return nil }
        return URL(fileURLWithPath: NSString(string: args[i+1]).expandingTildeInPath, isDirectory: true)
    }
}

@main
enum TripsMain {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.contains("--list") {
            do {
                let root = SettingsRoot.override(args) ?? SettingsRoot.saved
                if args.contains("--show-root") { print(root.path) }
                let trips = try TripLibrary.scan(root)
                let idx = args.firstIndex(of: "--query")
                let query = idx.flatMap { args.indices.contains($0+1) ? args[$0+1] : nil } ?? ""
                for trip in TripLibrary.visible(trips, query: query, sort: .date) { print(trip.name.folder) }
            } catch {
                FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
                exit(1)
            }
        } else { TripsApp.main() }
    }
}

struct TripsApp: App {
    @State private var store = TripStore()
    var body: some Scene {
        Window("Trips", id: "trips") { Browser().environment(store) }
            .defaultSize(width: 980, height: 640)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Trip…") { store.sheet = .trip }
                        .keyboardShortcut("n").disabled(!store.ready || store.sheet != nil)
                }
                CommandGroup(after: .newItem) {
                    Button("Open in Finder") { store.openSelection() }.keyboardShortcut("o")
                        .disabled(store.selected == nil)
                    Button("Open Journal") { store.openJournal() }.keyboardShortcut("j")
                        .disabled(store.selected == nil)
                    Button("Open Expenses") { store.openExpenses() }.keyboardShortcut("e")
                        .disabled(store.selected == nil)
                    Button("Open in Terminal") { store.terminal() }.keyboardShortcut("t", modifiers: [.command, .option])
                        .disabled(store.selected == nil)
                    Divider()
                    Button("Reload Trips") { store.reload() }.keyboardShortcut("r")
                }
                CommandGroup(after: .textEditing) {
                    Button("Focus Search") { store.focusSearch += 1 }.keyboardShortcut("f")
                    Button("Focus Trip List") { store.focusList += 1 }.keyboardShortcut("l")
                }
            }
        Window("Destinations", id: "destinations") {
            DestinationsWindow().id(store.root).environment(store)
        }
        .defaultSize(width: 940, height: 640)
        .defaultLaunchBehavior(.suppressed)
        Settings {
            Form {
                LabeledContent("Trips folder") {
                    Text(store.root.path).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
                }
                Button("Choose Folder…") { store.chooseRoot() }
            }
            .formStyle(.grouped).frame(width: 460)
        }
    }
}

enum TripSheet: String, Identifiable {
    case trip, hotel
    var id: String { rawValue }
}

@MainActor @Observable
final class TripStore {
    var root = SettingsRoot.override(CommandLine.arguments) ?? SettingsRoot.saved
    var trips: [Trip] = []
    var sort = TripSort(rawValue: SettingsRoot.defaults.string(forKey: "sort") ?? "") ?? .date {
        didSet { SettingsRoot.defaults.set(sort.rawValue, forKey: "sort") }
    }
    var query = "" {
        didSet {
            if !query.isEmpty {
                for section in sections where !section.trips.isEmpty { collapsed.remove(section.phase) }
            }
            selection = firstVisibleID
        }
    }
    var selection: URL?
    private(set) var today = Day(local: .now)
    var collapsed: Set<TripPhase> = []
    var sections: [TripSection] { TripLibrary.sections(trips, query: query, sort: sort, on: today) }
    private var firstVisibleID: URL? {
        sections.first { !collapsed.contains($0.phase) && !$0.trips.isEmpty }?.trips.first?.id
    }
    var selected: Trip? { trips.first { $0.id == selection } }
    var sheet: TripSheet?
    var loadError: String?
    var error: String?
    var ready = false
    private(set) var changingAccounting = false
    var revision = 0
    var focusSearch = 0
    var focusList = 0
    private var scanID = UUID()

    func updateToday(_ date: Date = .now) {
        let day = Day(local: date)
        guard day != today else { return }
        if let trip = selected, trip.phase(on: today) != trip.phase(on: day) {
            collapsed.remove(trip.phase(on: day))
        }
        today = day
    }

    func setClosed(_ closed: Bool, for trip: Trip) async {
        guard ready, !changingAccounting, selected?.id == trip.id else { return }
        let archive = root
        updateToday()
        changingAccounting = true
        defer { changingAccounting = false }
        do {
            try await Task.detached { try TripClosure.setClosed(closed, for: trip, on: Day(local: .now)) }.value
        } catch {
            if root == archive { self.error = error.localizedDescription }
        }
        if root == archive { reload(selecting: selection == trip.id ? trip.id : nil) }
    }

    func reload(selecting preferred: URL? = nil) {
        updateToday()
        let root = self.root, token = UUID()
        scanID = token
        ready = false
        loadError = nil
        Task {
            do {
                let items = try await Task.detached { try TripLibrary.scan(root) }.value
                guard scanID == token else { return }
                trips = items
                let wanted = preferred ?? selection
                if let section = sections.first(where: { $0.trips.contains { $0.id == wanted } }),
                   preferred != nil || !collapsed.contains(section.phase) {
                    if preferred != nil { collapsed.remove(section.phase) }
                    selection = wanted
                } else { selection = firstVisibleID }
                ready = true
                revision += 1
            } catch {
                guard scanID == token else { return }
                trips = []
                selection = nil
                loadError = error.localizedDescription
            }
        }
    }

    func chooseRoot() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = root
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url
        SettingsRoot.defaults.set(url.path, forKey: "tripArchivePath")
        trips = []
        selection = nil
        query = ""
        reload()
    }

    func open(_ url: URL) {
        if !NSWorkspace.shared.open(url) { error = "macOS could not open \(url.lastPathComponent)." }
    }
    func openSelection() { if let trip = selected { open(trip.url) } }
    func openJournal() {
        guard let trip = selected else { return }
        do { open(try TripFiles.journal(trip)) } catch { self.error = error.localizedDescription }
    }
    func openExpenses() {
        guard let trip = selected else { return }
        do { open(try TripFiles.expenses(trip)); revision += 1 } catch { self.error = error.localizedDescription }
    }
    func terminal() {
        guard let trip = selected else { return }
        Task { do { try await Terminal.open(trip.url) } catch { self.error = error.localizedDescription } }
    }
}

/// The app and the archive's command-line tool use the same CSV reader.
enum ExpenseCalculator {
    static func total(_ trip: Trip) throws -> String {
        guard let tool = Bundle.main.url(forResource: "expenses", withExtension: nil) else {
            throw TripError("The expense calculator is missing. Open the built Trips.app.")
        }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-I", tool.path, trip.url.appending(path: "expenses.csv").path]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard process.terminationStatus == 0 else { throw TripError(output) }
        return output
    }
}
