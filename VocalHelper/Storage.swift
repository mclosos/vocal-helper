import Foundation
import VocalCore

/// JSON files in Application Support. Presets live in code and are not stored.
struct Storage: Sendable {
    /// What the history list shows.
    struct SessionSummary: Identifiable, Sendable {
        var url: URL
        var startedAt: Date
        var exerciseName: String
        var id: URL { url }
    }

    private struct Header: Decodable {
        var startedAt: Date
        var exerciseName: String
    }

    private let root = URL.applicationSupportDirectory.appending(path: "VocalHelper", directoryHint: .isDirectory)

    private var sequencesURL: URL { root.appending(path: "sequences.json") }
    private var scalesURL: URL { root.appending(path: "scales.json") }
    private var sessionsURL: URL { root.appending(path: "sessions", directoryHint: .isDirectory) }

    func loadSequences() throws -> [NoteSequence] {
        try loadList(from: sequencesURL)
    }

    func saveSequences(_ sequences: [NoteSequence]) throws {
        try write(sequences, to: sequencesURL)
    }

    func loadScales() throws -> [ScaleSet] {
        try loadList(from: scalesURL)
    }

    func saveScales(_ scales: [ScaleSet]) throws {
        try write(scales, to: scalesURL)
    }

    func saveSession(_ record: SessionRecord) throws {
        // Colons are not welcome in file names.
        let date = record.startedAt.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        try write(record, to: sessionsURL.appending(path: "\(date)-\(record.id.uuidString).json"))
    }

    func loadSession(at url: URL) throws -> SessionRecord {
        try decoder.decode(SessionRecord.self, from: Data(contentsOf: url))
    }

    /// Where a recording goes, next to the session files.
    func audioURL(named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: sessionsURL, withIntermediateDirectories: true)
        return sessionsURL.appending(path: name)
    }

    /// For the recording of a session that ended without attempts.
    func deleteAudio(named names: [String]) {
        for name in names {
            // Best effort: a leftover file harms nothing.
            try? FileManager.default.removeItem(at: sessionsURL.appending(path: name))
        }
    }

    /// Newest first. Unreadable files are left alone and counted.
    func sessionSummaries() throws -> (sessions: [SessionSummary], unreadable: Int) {
        guard FileManager.default.fileExists(atPath: sessionsURL.path) else { return ([], 0) }
        let files = try FileManager.default
            .contentsOfDirectory(at: sessionsURL, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        let sessions = files.compactMap { url -> SessionSummary? in
            guard let data = try? Data(contentsOf: url),
                  let header = try? decoder.decode(Header.self, from: data)
            else { return nil }
            return SessionSummary(url: url, startedAt: header.startedAt, exerciseName: header.exerciseName)
        }
        return (sessions.sorted { $0.startedAt > $1.startedAt }, files.count - sessions.count)
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A missing file is an empty list; an unreadable one is an error, so that it is not overwritten.
    private func loadList<T: Decodable>(from url: URL) throws -> [T] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try decoder.decode([T].self, from: Data(contentsOf: url))
    }

    private func write(_ value: some Encodable, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: url, options: .atomic)
    }
}
