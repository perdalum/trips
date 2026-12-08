import Foundation
import Darwin

enum TripFiles {
    static let csvHeader = "date, text, amount\n"
    static let fallback = """
    ---
    title: {title-yaml}
    start-date: "{start}"
    end-date: "{end}"
    created: "{created}"
    ---

    # {title}

    ## Description

    ## Tasks

    ## Journal

    """

    static func component(_ input: String, label: String) throws -> String {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("/"), value.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw TripError("Enter a \(label) on one line, without a slash.")
        }
        return value
    }

    static func type(_ url: URL) throws -> mode_t? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT }
        if errno == ENOENT { return nil }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    static func publish(_ staged: URL, at destination: URL) throws {
        guard renamex_np(staged.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw POSIXError(.EEXIST) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    static func ensure(_ url: URL, content: () throws -> String) throws -> URL {
        if let type = try type(url) {
            guard type == S_IFREG else { throw TripError("Expected a regular file at \(url.path).") }
            return url
        }
        if url.pathExtension == "md" {
            let org = url.deletingPathExtension().appendingPathExtension("org")
            if try type(org) != nil { throw TripError("Migrate \(org.lastPathComponent) before opening this Markdown note.") }
        }
        let stage = url.deletingLastPathComponent().appending(path: ".trips-\(UUID()).tmp")
        let data = Data(try content().utf8)
        try data.write(to: stage, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: stage) }
        do { try publish(stage, at: url) }
        catch let err as POSIXError where err.code == .EEXIST {
            guard try type(url) == S_IFREG else { throw err }
        }
        return url
    }

    static func render(_ name: TripName, root: URL) throws -> String {
        let url = root.appending(path: "template-travel-journal.md")
        let template: String
        if try type(url) != nil { template = try String(contentsOf: url, encoding: .utf8) }
        else { template = fallback }
        let encoded = try JSONEncoder().encode(name.folder)
        let values = ["{title-yaml}": String(decoding: encoded, as: UTF8.self), "{title}": name.folder,
                      "{start}": name.start.iso, "{end}": name.end.iso, "{created}": Day(local: .now).iso]
        return template.replacing(/\{(?:title-yaml|title|start|end|created)\}/) { values[String($0.output)]! }
    }

    static func journal(_ trip: Trip) throws -> URL {
        try ensure(trip.url.appending(path: trip.name.journal)) {
            try render(trip.name, root: trip.url.deletingLastPathComponent())
        }
    }

    static func expenses(_ trip: Trip) throws -> URL {
        try ensure(trip.url.appending(path: "expenses.csv")) { csvHeader }
    }

    static func hotel(_ input: String, trip: Trip) throws -> URL {
        let name = try component(input, label: "hotel name")
        let url = trip.url.appending(path: "Hotel \(name).md")
        let legacy = url.deletingPathExtension().appendingPathExtension("txt")
        if try type(url) == nil, try type(legacy) == S_IFREG { return legacy }
        return try ensure(url) { "# Hotel \(name)\n\n" }
    }

    static func create(_ name: TripName, in root: URL) throws -> URL {
        let fm = FileManager.default
        let stage = root.appending(path: ".trips-\(UUID())", directoryHint: .isDirectory)
        let destination = root.appending(path: name.folder, directoryHint: .isDirectory)
        let journal = try render(name, root: root)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        try Data(journal.utf8).write(to: stage.appending(path: name.journal), options: .withoutOverwriting)
        try Data(csvHeader.utf8).write(to: stage.appending(path: "expenses.csv"), options: .withoutOverwriting)
        do { try publish(stage, at: destination) }
        catch let err as POSIXError where err.code == .EEXIST {
            throw TripError("A trip named “\(name.folder)” already exists.")
        }
        return destination
    }
}
