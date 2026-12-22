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
        #expect(result.allAttempts.inToleranceRatio == 2.0 / 3)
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

    @Test func emptySession() {
        let result = report([])
        #expect(result.steps.map(\.latest) == [nil, nil])
        #expect(result.allAttempts.attemptCount == 0)
        #expect(result.allAttempts.medianSignedCents == nil)
        #expect(result.allAttempts.inToleranceRatio == nil)
        #expect(result.allAttempts.validCoverage == 0)
    }
}
