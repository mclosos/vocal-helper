import Foundation
import Testing
@testable import VocalCore

struct SessionReportTests {
    private let steps = [Step(rule: .note(midi: 57)), Step(rule: .note(midi: 57))]

    private func attempt(step: Int, cents: [Double?]) -> Attempt {
        let frames = cents.map { Synthetic.scored(cents: $0) }
        return Attempt(
            id: UUID(),
            stepID: steps[step].id,
            frames: frames,
            stats: StepStats.compute(frames, thresholds: Thresholds(), a4: 440, frameDuration: Synthetic.frameDuration),
            end: .manual
        )
    }

    private func close(_ value: Double?, _ expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-9 } ?? false
    }

    private func report(_ attempts: [Attempt], thresholds: Thresholds = Thresholds()) -> SessionReport {
        SessionReport(
            steps: steps, attempts: attempts, thresholds: thresholds, a4: 440,
            frameDuration: Synthetic.frameDuration
        )
    }

    private var practice: [Attempt] {
        [
            attempt(step: 0, cents: Array(repeating: 200, count: 10)),
            attempt(step: 0, cents: Array(repeating: 5, count: 10)),
            attempt(step: 1, cents: Array(repeating: 15, count: 10)),
        ]
    }

    @Test func latestAndAllAttemptsAreSeparate() {
        let result = report(practice)
        #expect(result.steps.map(\.attemptCount) == [2, 1])
        #expect(result.latestAttempts.attemptCount == 2)
        #expect(result.latestAttempts.medianSignedCents == 10)
        #expect(result.latestAttempts.inToleranceRatio == 1)
        #expect(result.allAttempts.attemptCount == 3)
        #expect(result.allAttempts.medianSignedCents == 15)
        #expect(close(result.allAttempts.inToleranceRatio, 2.0 / 3))
        #expect(result.latestAttempts.totalStableHit == 20 * Synthetic.frameDuration)
    }

    @Test func thresholdsRegradeTheSameAttempts() {
        let result = report(practice, thresholds: Thresholds(green: 10, red: 30))
        #expect(result.latestAttempts.inToleranceRatio == 0.5)
        #expect(result.steps[1].latestStats?.inToleranceRatio == 0)
    }

    @Test func silenceLowersCoverageOnly() {
        let result = report([attempt(step: 0, cents: [10, 10]), attempt(step: 1, cents: [nil, nil])])
        #expect(result.allAttempts.validCoverage == 0.5)
        #expect(result.allAttempts.medianSignedCents == 10)
    }

    @Test func scalePracticeIsBrokenDownByTargetNote() throws {
        let step = Step(rule: .scale(ScaleSet.presets[0]))
        func frames(_ count: Int, target: Int, cents: Double, inSet: Bool = true) -> [ScoredFrame] {
            Array(
                repeating: ScoredFrame(
                    frame: Synthetic.frame(cents: cents), targetMidi: target, cents: cents, counted: true,
                    detectedInSet: inSet, detectedInRange: true
                ),
                count: count
            )
        }
        let sung = frames(10, target: 55, cents: 5) + frames(30, target: 52, cents: 100, inSet: false)
        let attempt = Attempt(
            id: UUID(), stepID: step.id, frames: sung,
            stats: StepStats.compute(sung, thresholds: Thresholds(), a4: 440, frameDuration: Synthetic.frameDuration),
            end: .manual
        )
        let result = SessionReport(
            steps: [step], attempts: [attempt], thresholds: Thresholds(), a4: 440,
            frameDuration: Synthetic.frameDuration
        )

        let breakdown = try #require(result.scale)
        #expect(breakdown.notes.map(\.midi) == [52, 55])
        #expect(breakdown.notes.map(\.medianSignedCents) == [100, 5])
        #expect(breakdown.notes.map(\.inToleranceRatio) == [0, 1])
        #expect(close(breakdown.notes[0].duration, 30 * Synthetic.frameDuration))
        #expect(close(breakdown.outOfSetRatio, 0.75))
        #expect(breakdown.outOfRangeRatio == 0)
    }

    @Test func otherExercisesHaveNoScaleBreakdown() {
        #expect(report(practice).scale == nil)
    }

    /// The sample rate halved between the attempts, so each frame of the second lasts twice as long.
    @Test func everyAttemptIsTimedByItsOwnFrameDuration() {
        var first = attempt(step: 0, cents: Array(repeating: 5, count: 10))
        first.frameDuration = 0.01
        var second = attempt(step: 1, cents: Array(repeating: 35, count: 5) + Array(repeating: nil, count: 5))
        second.frameDuration = 0.02
        let result = report([first, second])

        #expect(result.steps[0].latestStats?.longestStableHit == 0.1)
        #expect(abs(result.allAttempts.totalStableHit - 0.1) < 1e-9)
        #expect(close(result.allAttempts.inToleranceRatio, 0.5))
        #expect(abs(result.allAttempts.validCoverage - 2.0 / 3) < 1e-9)
    }

    @Test func emptySession() {
        let result = report([])
        #expect(result.steps.map(\.latest) == [nil, nil])
        #expect(result.allAttempts.attemptCount == 0)
        #expect(result.allAttempts.medianSignedCents == nil)
        #expect(result.allAttempts.inToleranceRatio == nil)
        #expect(result.allAttempts.validCoverage == 0)
    }
}
