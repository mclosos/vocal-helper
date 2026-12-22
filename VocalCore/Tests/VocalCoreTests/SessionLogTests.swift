import Foundation
import Testing
@testable import VocalCore

struct SessionLogTests {
    private func attempt(at step: Step) -> Attempt {
        Attempt(
            id: UUID(), stepID: step.id, frames: [],
            stats: StepStats.compute([], thresholds: Thresholds(), a4: 440, frameDuration: 0.01),
            end: .manual
        )
    }

    private func record(_ log: SessionLog, steps: [Step]? = nil) -> SessionRecord? {
        log.record(mode: "single", exerciseName: "Test", steps: steps, settings: TrainerSettings(), frameDuration: 0.01)
    }

    @Test func attemptsAddUpAcrossTargetChanges() throws {
        var log = SessionLog()
        let low = log.step(forNote: 57)
        let high = log.step(forNote: 59)
        log.add([attempt(at: low)], of: [low])
        log.add([attempt(at: high)], of: [high])
        // Back to the first note: the same step again.
        let again = log.step(forNote: 57)
        #expect(again == low)
        log.add([attempt(at: low)], of: [low])

        let result = try #require(record(log))
        #expect(result.steps == [low, high])
        #expect(result.attempts.map(\.stepID) == [low.id, high.id, low.id])
    }

    @Test func aWholeExerciseKeepsItsUntriedSteps() {
        var log = SessionLog()
        let steps = NoteSequence.presets[0].makeSteps()
        log.add([attempt(at: steps[1])], of: steps)
        #expect(record(log, steps: steps)?.steps == steps)
    }

    @Test func nothingToRecordWithoutAttempts() {
        var log = SessionLog()
        let started = log.begin(at: Date(timeIntervalSince1970: 1))
        let startedAgain = log.begin(at: Date(timeIntervalSince1970: 2))
        #expect(started)
        #expect(!startedAgain)
        #expect(log.startedAt == Date(timeIntervalSince1970: 1))
        #expect(record(log) == nil)
    }
}
