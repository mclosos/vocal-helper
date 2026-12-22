import Foundation
import Testing
@testable import VocalCore

struct ScaleEvaluationTests {
    private static let pentatonic = ScaleSet.presets[0]
    private static let chromatic = ScaleSet(name: "Range", tonic: 0, type: .chromatic, lowMidi: 47, highMidi: 64)

    /// `sung` is a fractional MIDI number.
    private func score(_ sung: Double, against scale: ScaleSet) -> ScoredFrame {
        var evaluator = StepEvaluator(
            rule: .scale(scale),
            thresholds: Thresholds(),
            a4: 440,
            config: EvaluatorConfig(settings: TrainerSettings(), frameDuration: Synthetic.frameDuration)
        )
        return evaluator.add(Synthetic.frame(cents: (sung - Double(Synthetic.target)) * 100))
    }

    @Test(arguments: [
        (pentatonic, 55.08, 55, 8.0, true, true),     // G3 + 8 cents
        (pentatonic, 53.0, 52, 100.0, false, true),   // F3 is out of the set
        (pentatonic, 76.0, 64, 1200.0, true, false),  // E5 is above the range
        (chromatic, 57.3, 57, 30.0, true, true),      // A3 + 30 cents
    ])
    func nearestAllowedTarget(
        scale: ScaleSet, sung: Double, target: Int, cents: Double, inSet: Bool, inRange: Bool
    ) throws {
        let frame = score(sung, against: scale)
        #expect(frame.targetMidi == target)
        #expect(abs(try #require(frame.cents) - cents) < 1e-6)
        #expect(frame.detectedInSet == inSet)
        #expect(frame.detectedInRange == inRange)
    }

    @Test func practiceRunsUntilStopped() {
        var settings = TrainerSettings()
        settings.stepTimeout = 1
        var engine = ExerciseEngine(
            steps: [Step(rule: .scale(Self.pentatonic))],
            settings: settings,
            frameDuration: Synthetic.frameDuration
        )
        engine.startListening()
        for frame in Synthetic.frames(5, cents: { _ in -200 }) {
            engine.add(frame)
        }
        #expect(engine.phase == .listening)
        #expect(engine.attempts.isEmpty)
        engine.stop()
        #expect(engine.attempts.map(\.end) == [.manual])
    }
}
