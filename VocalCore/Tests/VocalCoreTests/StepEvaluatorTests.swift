import Foundation
import Testing
@testable import VocalCore

struct StepEvaluatorTests {
    private func evaluate(_ frames: [PitchFrame]) -> StepEvaluator {
        var evaluator = StepEvaluator(
            rule: .note(midi: Synthetic.target),
            thresholds: Thresholds(),
            a4: 440,
            config: EvaluatorConfig(settings: TrainerSettings(), frameDuration: Synthetic.frameDuration)
        )
        for frame in frames {
            evaluator.add(frame)
        }
        return evaluator
    }

    @Test func steadyHitSucceedsAfterTheOnset() throws {
        let evaluator = evaluate(Synthetic.frames(1) { _ in 5 })
        #expect(evaluator.isSuccess)
        let first = try #require(evaluator.frames.first { $0.counted })
        #expect(abs(first.frame.timestamp - 0.1) <= Synthetic.frameDuration)
    }

    /// B3 and A4 sung for A3: the octave is part of the error.
    @Test(arguments: [200.0, 1200.0])
    func wrongNoteNeverSucceeds(offset: Double) {
        let evaluator = evaluate(Synthetic.frames(1) { _ in offset })
        #expect(!evaluator.isSuccess)
        #expect(evaluator.frames.allSatisfy { abs(($0.cents ?? 0) - offset) < 1e-6 })
    }

    @Test func silenceIsNotGraded() {
        let evaluator = evaluate(Synthetic.frames(2) { _ in nil })
        #expect(!evaluator.isSuccess)
        #expect(evaluator.stats().validFrames == 0)
    }

    /// The number of yellow frames in every 20; the rest are green.
    @Test(arguments: [(10, false), (3, true)])
    func greenRatio(yellow: Int, succeeds: Bool) {
        let evaluator = evaluate(Synthetic.frames(1) { $0 % 20 < yellow ? 35 : 5 })
        #expect(evaluator.isSuccess == succeeds)
    }

    @Test func tooLittleVoiceDoesNotSucceed() {
        let frames = Synthetic.frames(0.25) { _ in 0 } + Synthetic.frames(1, from: 0.25) { _ in nil }
        #expect(!evaluate(frames).isSuccess)
    }

    @Test func aLongPauseStartsANewOnset() {
        let frames = Synthetic.frames(0.3) { _ in 0 }
            + Synthetic.frames(0.2, from: 0.3) { _ in nil }
            + Synthetic.frames(0.3, from: 0.5) { _ in 0 }
        let second = evaluate(frames).frames.filter { $0.frame.timestamp >= 0.5 }
        #expect(second.filter { $0.frame.timestamp < 0.59 }.allSatisfy { !$0.counted })
        #expect(second.filter { $0.frame.timestamp > 0.61 }.allSatisfy { $0.counted })
    }

    @Test func aShortDropoutDoesNot() {
        let frames = Synthetic.frames(0.3) { _ in 0 }
            + Synthetic.frames(0.05, from: 0.3) { _ in nil }
            + Synthetic.frames(0.3, from: 0.35) { _ in 0 }
        let afterOnset = evaluate(frames).frames.filter { $0.frame.timestamp > 0.11 }
        #expect(afterOnset.allSatisfy { $0.counted })
    }
}
