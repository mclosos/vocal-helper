import Foundation
import Observation
import VocalCore

/// The user's own sequences and scales, saved on every change.
@MainActor
@Observable
final class Library {
    /// `nil` if the file could not be read, so that it is never overwritten.
    private(set) var sequences: [NoteSequence]?
    private(set) var scales: [ScaleSet]?
    @ObservationIgnored private let storage = Storage()
    @ObservationIgnored private var report: (String) -> Void = { _ in }

    func load(reportingProblemsTo report: @escaping (String) -> Void) {
        self.report = report
        do {
            sequences = try storage.loadSequences()
        } catch {
            report("Cannot read saved sequences, so changes to them are not saved: \(error.localizedDescription)")
        }
        do {
            scales = try storage.loadScales()
        } catch {
            report("Cannot read saved scales, so changes to them are not saved: \(error.localizedDescription)")
        }
    }

    func keep(_ sequence: NoteSequence) {
        guard var saved = sequences else { return }
        Self.upsert(sequence, into: &saved)
        write(saved)
    }

    func keep(_ scale: ScaleSet) {
        guard var saved = scales else { return }
        Self.upsert(scale, into: &saved)
        write(saved)
    }

    func deleteSequence(_ id: NoteSequence.ID) {
        guard let saved = sequences else { return }
        write(saved.filter { $0.id != id })
    }

    func deleteScale(_ id: ScaleSet.ID) {
        guard let saved = scales else { return }
        write(saved.filter { $0.id != id })
    }

    private static func upsert<T: Identifiable>(_ item: T, into list: inout [T]) {
        if let index = list.firstIndex(where: { $0.id == item.id }) {
            list[index] = item
        } else {
            list.append(item)
        }
    }

    private func write(_ saved: [NoteSequence]) {
        sequences = saved
        attempt { try storage.saveSequences(saved) }
    }

    private func write(_ saved: [ScaleSet]) {
        scales = saved
        attempt { try storage.saveScales(saved) }
    }

    private func attempt(_ save: () throws -> Void) {
        do {
            try save()
        } catch {
            report("Cannot save: \(error.localizedDescription)")
        }
    }
}
