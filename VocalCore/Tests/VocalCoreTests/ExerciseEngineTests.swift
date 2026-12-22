import Foundation
import Testing
@testable import VocalCore

struct ExerciseEngineTests {
    private func makeEngine(timeout: TimeInterval? = nil) -> ExerciseEngine {
        var settings = TrainerSettings()
        settings.stepTimeout = timeout
        return ExerciseEngine(
            steps: [Step(rule: .note(midi: Synthetic.target))],
            settings: settings,
            frameDuration: Synthetic.frameDuration
        )
    }

    private func feed(_ engine: inout ExerciseEngine, _ frames: [PitchFrame]) {
        for frame in frames {
            engine.add(frame)
        }
    }

    @Test func theReferenceIsNotSinging() {
        var engine = makeEngine()
        engine.referenceStarted()
        feed(&engine, Synthetic.frames(1) { _ in 0 })
        #expect(engine.phase == .playingReference)
        #expect(engine.attempts.isEmpty)
    }

    @Test func theReferenceTailIsDropped() throws {
        var engine = makeEngine()
        engine.referenceStarted()
        engine.referenceEnded()
        feed(&engine, Synthetic.frames(0.3, from: 1) { _ in 0 })
        let first = try #require(engine.currentEvaluator?.frames.first)
        #expect(first.frame.timestamp >= 1.15)
    }

    @Test func aSteadyHitFinishes() {
        var engine = makeEngine()
        engine.startListening()
        feed(&engine, Synthetic.frames(1) { _ in 0 })
        #expect(engine.phase == .finished)
        #expect(engine.attempts.map(\.end) == [.success])
    }

    @Test func stoppingSilenceRecordsAnEmptyAttempt() {
        var engine = makeEngine()
        engine.startListening()
        feed(&engine, Synthetic.frames(1) { _ in nil })
        engine.stop()
        #expect(engine.phase == .idle)
        #expect(engine.attempts.map(\.end) == [.manual])
        #expect(engine.attempts.first?.stats.validFrames == 0)
    }

    @Test func timeoutRecordsTheActualResult() {
        var engine = makeEngine(timeout: 2)
        engine.startListening()
        feed(&engine, Synthetic.frames(3) { _ in 200 })
        #expect(engine.phase == .idle)
        #expect(engine.attempts.map(\.end) == [.timeout])
        #expect(engine.attempts.first?.stats.semitoneOffset == 2)
    }

    @Test func repeatingKeepsEarlierAttempts() {
        var engine = makeEngine()
        engine.startListening()
        feed(&engine, Synthetic.frames(1) { _ in 0 })
        engine.repeatCurrent()
        #expect(engine.phase == .idle)
        engine.startListening()
        feed(&engine, Synthetic.frames(1, from: 1) { _ in 0 })
        #expect(engine.attempts.count == 2)
    }

    @Test func aCutOffReferenceLeavesTheExerciseIdle() {
        var engine = makeEngine()
        engine.referenceStarted()
        engine.referenceInterrupted()
        #expect(engine.phase == .idle)
        engine.referenceEnded()
        #expect(engine.phase == .idle)
    }

    @Test func scalePracticeGoesOnAfterPreviews() {
        var engine = ExerciseEngine(
            steps: [Step(rule: .scale(ScaleSet.presets[0]))],
            settings: TrainerSettings(),
            frameDuration: Synthetic.frameDuration
        )
        engine.startListening()
        // A second key is clicked while the first one still sounds.
        engine.referenceStarted()
        engine.referenceInterrupted()
        #expect(engine.isPracticing)
        engine.referenceStarted()
        engine.previewEnded()
        #expect(engine.phase == .listening)

        engine.referenceStarted()
        engine.stop()
        #expect(!engine.isPracticing)
    }

    @Test func aPreviewDoesNotStartAnExercise() {
        var engine = makeEngine()
        engine.startListening()
        engine.referenceStarted()
        engine.previewEnded()
        #expect(engine.phase == .idle)
    }

    @Test func everyAttemptKeepsItsTuning() {
        var engine = makeEngine()
        engine.startListening()
        engine.stop()
        engine.settings.a4 = 432
        engine.startListening()
        engine.stop()
        #expect(engine.attempts.map(\.a4) == [440, 432])
        #expect(engine.attempts.map(\.frameDuration) == [Synthetic.frameDuration, Synthetic.frameDuration])
    }

    /// Replaying the reference must not erase what was sung.
    @Test func replayingTheReferenceKeepsAHeardAttempt() {
        var engine = makeEngine()
        engine.startListening()
        feed(&engine, Synthetic.frames(0.5) { _ in 200 })
        engine.referenceStarted()
        #expect(engine.attempts.map(\.end) == [.manual])
    }
}
