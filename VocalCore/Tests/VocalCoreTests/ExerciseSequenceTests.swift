import Foundation
import Testing
@testable import VocalCore

struct ExerciseSequenceTests {
    /// Feeds a sung note or, with `midi == nil`, silence; time keeps running across calls.
    private struct Singer {
        var engine: ExerciseEngine
        var time: TimeInterval = 0

        init(notes: [Int] = [59, 59, 57, 57]) {
            engine = ExerciseEngine(
                steps: NoteSequence(name: "Test", notes: notes).makeSteps(),
                settings: TrainerSettings(),
                frameDuration: Synthetic.frameDuration
            )
        }

        mutating func sing(_ midi: Int?, for duration: TimeInterval, detune: Double = 0) {
            let cents = midi.map { Double($0 - Synthetic.target) * 100 + detune }
            for frame in Synthetic.frames(duration, from: time, cents: { _ in cents }) {
                engine.add(frame)
            }
            time += duration
        }
    }

    /// Spec §8: repeated notes are separate steps and none is skipped.
    @Test func chorusAnchors() {
        var singer = Singer()
        singer.engine.startListening()
        for note in [59, 59, 57, 57] {
            singer.sing(note, for: 0.8)
            singer.sing(nil, for: 0.3)
        }
        #expect(singer.engine.phase == .finished)
        #expect(singer.engine.attempts.map(\.end) == [.success, .success, .success, .success])
        #expect(singer.engine.attempts.map(\.stepID) == singer.engine.steps.map(\.id))
    }

    @Test func aHeldNoteCountsForOneStepOnly() {
        var singer = Singer()
        singer.engine.startListening()
        singer.sing(59, for: 2)
        #expect(singer.engine.currentIndex == 1)
        #expect(singer.engine.attempts.count == 1)
    }

    @Test func aNoteStillHeldAfterAManualMoveDoesNotCount() {
        var singer = Singer()
        singer.engine.startListening()
        singer.sing(59, for: 0.2)
        singer.engine.next()
        singer.engine.startListening()
        singer.sing(59, for: 1)
        #expect(singer.engine.attempts.map(\.end) == [.manual])
    }

    @Test func singingRightAfterAMoveInSilenceCounts() {
        var singer = Singer()
        singer.sing(nil, for: 0.5)
        singer.engine.next()
        singer.engine.startListening()
        singer.sing(59, for: 0.8)
        #expect(singer.engine.attempts.map(\.end) == [.success])
    }

    @Test func theReferenceOfEachStepMakesNoAttempt() {
        var singer = Singer()
        for index in singer.engine.steps.indices {
            singer.engine.select(index: index)
            singer.engine.referenceStarted()
            singer.sing(59, for: 1)
            singer.engine.referenceEnded()
            singer.engine.stop()
        }
        #expect(singer.engine.attempts.allSatisfy { $0.stats.validFrames == 0 })
    }

    @Test func aFailedStepStaysInTheHistory() throws {
        var singer = Singer()
        singer.engine.select(index: 1)
        singer.engine.startListening()
        singer.sing(59, for: 1, detune: 200)
        singer.engine.stop()
        singer.engine.next()
        #expect(singer.engine.currentIndex == 2)

        singer.engine.select(index: 1)
        singer.engine.startListening()
        singer.sing(nil, for: 0.3)
        singer.sing(59, for: 0.8)

        let step = singer.engine.steps[1].id
        #expect(singer.engine.attempts.attempts(for: step).map(\.end) == [.manual, .success])
        #expect(try #require(singer.engine.attempts.latest(for: step)).end == .success)
    }

    @Test func movingWhileListeningRecordsTheAttempt() {
        var singer = Singer()
        singer.engine.startListening()
        singer.engine.next()
        #expect(singer.engine.attempts.map(\.end) == [.manual])
        #expect(singer.engine.phase == .idle)
    }

    @Test func theLastStepFinishes() {
        var singer = Singer(notes: [57, 59])
        singer.engine.startListening()
        singer.sing(57, for: 0.8)
        singer.sing(nil, for: 0.3)
        singer.sing(59, for: 0.8)
        #expect(singer.engine.phase == .finished)
    }

    @Test func anEmptySequenceNeverListens() {
        var singer = Singer(notes: [])
        singer.engine.startListening()
        singer.sing(57, for: 1)
        #expect(singer.engine.phase == .idle)
        #expect(singer.engine.attempts.isEmpty)
    }
}
