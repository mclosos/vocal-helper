import Foundation
import Testing
@testable import VocalCore

struct StepStatsTests {
    private func stats(_ frames: [ScoredFrame]) -> StepStats {
        StepStats.compute(frames, thresholds: Thresholds(), a4: 440, frameDuration: Synthetic.frameDuration)
    }

    private func close(_ value: Double?, _ expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-6 } ?? false
    }

    @Test(arguments: [
        (200.0, 2, 0.0, 59, 0.0),
        (15.0, 0, 15.0, 57, 1.0),
    ])
    func constantError(cents: Double, semitones: Int, fine: Double, detected: Int, inTolerance: Double) {
        let result = stats(Array(repeating: Synthetic.scored(cents: cents), count: 10))
        #expect(result.semitoneOffset == semitones)
        #expect(close(result.fineCents, fine))
        #expect(result.detectedMidi == detected)
        #expect(result.inToleranceRatio == inTolerance)
    }

    @Test func invalidFramesLowerCoverageOnly() {
        let frames = Array(repeating: Synthetic.scored(cents: 10), count: 5)
            + Array(repeating: Synthetic.scored(cents: nil), count: 5)
        let result = stats(frames)
        #expect(result.validCoverage == 0.5)
        #expect(close(result.medianSignedCents, 10))
    }

    @Test func uncountedFramesAreIgnored() {
        let counted = Array(repeating: Synthetic.scored(cents: 10), count: 5)
        let uncounted = Array(repeating: Synthetic.scored(cents: 300, counted: false), count: 20)
        #expect(stats(counted + uncounted) == stats(counted))
    }

    @Test func longestStableHit() {
        let green = Synthetic.scored(cents: 0)
        let frames = Array(repeating: green, count: 3) + [Synthetic.scored(cents: 35)]
            + Array(repeating: green, count: 5)
        #expect(stats(frames).longestStableHit == 5 * Synthetic.frameDuration)
    }

    @Test func emptyInput() {
        let result = stats([])
        #expect(result.countedFrames == 0)
        #expect(result.validCoverage == 0)
        #expect(result.longestStableHit == 0)
        #expect(result.medianSignedCents == nil)
        #expect(result.detectedMidi == nil)
        #expect(result.semitoneOffset == nil)
    }
}
