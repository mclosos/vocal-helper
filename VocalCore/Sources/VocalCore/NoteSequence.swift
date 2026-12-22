import Foundation

/// An ordered list of target notes. Repeated notes are separate steps.
public struct NoteSequence: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    /// MIDI numbers.
    public var notes: [Int]

    public init(id: UUID = UUID(), name: String, notes: [Int] = []) {
        self.id = id
        self.name = name
        self.notes = notes
    }

    public mutating func append(_ midi: Int) {
        notes.append(midi)
    }

    public mutating func remove(at index: Int) {
        guard notes.indices.contains(index) else { return }
        notes.remove(at: index)
    }

    /// Same semantics as SwiftUI's `move(fromOffsets:toOffset:)`: `destination` is an offset before the move.
    public mutating func move(from source: IndexSet, to destination: Int) {
        let offsets = source.filter { notes.indices.contains($0) }
        let moved = offsets.map { notes[$0] }
        for offset in offsets.reversed() {
            notes.remove(at: offset)
        }
        let insertion = destination - offsets.count { $0 < destination }
        notes.insert(contentsOf: moved, at: max(0, min(notes.count, insertion)))
    }

    public func makeSteps() -> [Step] {
        notes.map { Step(rule: .note(midi: $0)) }
    }

    /// The identifiers are fixed, so that saved sessions keep referring to the same preset.
    public static let presets: [NoteSequence] = [
        NoteSequence(
            id: UUID(uuid: (0x6F, 0x1C, 0x0B, 0x52, 0x3A, 0x7E, 0x4C, 0x19, 0x9E, 0x21, 0x5D, 0x0A, 0x84, 0x66, 0x2B, 0x01)),
            name: "Chorus anchors",
            notes: [59, 59, 57, 57]
        ),
    ]
}
