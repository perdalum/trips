import Darwin
import Foundation

enum TripPhase: String, CaseIterable {
    case upcoming = "Upcoming", completed = "Completed", closed = "Closed"

    var symbol: String {
        switch self {
        case .upcoming: "calendar"
        case .completed: "receipt"
        case .closed: "checkmark.circle"
        }
    }
}

enum TripClosure: Hashable {
    case open, closed(Day), unreadable

    static let filename = ".trips-closed"

    static func read(in folder: URL) -> Self {
        let url = folder.appending(path: filename)
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return errno == ENOENT ? .open : .unreadable }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 32,
              let data = try? file.read(upToCount: 33), let text = String(data: data, encoding: .utf8),
              let day = Day(iso: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return .unreadable }
        return .closed(day)
    }

    static func setClosed(_ closed: Bool, for trip: Trip, on day: Day) throws {
        guard try TripFiles.type(trip.url) == S_IFDIR else { throw TripError("The trip folder is unavailable.") }
        let url = trip.url.appending(path: filename)
        let current = read(in: trip.url)
        switch (closed, current) {
        case (true, .open):
            guard trip.name.end < day else { throw TripError("A trip can be closed after its end date.") }
            _ = try TripFiles.ensure(url) { day.iso + "\n" }
            guard case .closed = read(in: trip.url) else { throw TripError("Could not verify the closing date.") }
        case (false, .closed):
            if unlink(url.path) != 0 && errno != ENOENT {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        case (_, .unreadable):
            throw TripError("Check \(filename) in the trip folder. Enter the closing date in YYYY-MM-DD format.")
        case (true, .closed), (false, .open):
            break
        }
    }
}

struct TripSection: Identifiable {
    let phase: TripPhase
    let trips: [Trip]
    var id: TripPhase { phase }
}
