import Foundation
import Testing
@testable import VocalCore

struct NoteSequenceTests {
    @Test func oneStepPerNote() {
        let steps = NoteSequence(name: "Test", notes: [59, 59, 57, 57]).makeSteps()
        #expect(steps.map(\.rule) == [.note(midi: 59), .note(midi: 59), .note(midi: 57), .note(midi: 57)])
        #expect(Set(steps.map(\.id)).count == 4)
    }

    @Test(arguments: [
        ([0], 4, [2, 3, 4, 1]),
        ([3], 0, [4, 1, 2, 3]),
        ([0, 2], 4, [2, 4, 1, 3]),
    ])
    func move(from: [Int], to: Int, expected: [Int]) {
        var sequence = NoteSequence(name: "Test", notes: [1, 2, 3, 4])
        sequence.move(from: IndexSet(from), to: to)
        #expect(sequence.notes == expected)
    }

    @Test func removingOutOfRangeIsIgnored() {
        var sequence = NoteSequence(name: "Test", notes: [1])
        sequence.remove(at: 10)
        #expect(sequence.notes == [1])
    }

    @Test func codableRoundTrip() throws {
        let sequence = NoteSequence.presets[0]
        let data = try JSONEncoder().encode(sequence)
        #expect(try JSONDecoder().decode(NoteSequence.self, from: data) == sequence)
    }
}
