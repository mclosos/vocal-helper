import Foundation
import Testing
@testable import VocalCore

/// Spec §8: nothing may lead to a false confident success. The whole chain runs on synthetic
/// samples: analyzer, gate and engine.
struct RobustnessTests {
    static let sampleRates = [44100.0, 48000.0]
    static let a3 = 57, b3 = 59, a4 = 69

    struct Outcome {
        var succeeded: Bool
        var attempt: Attempt
    }

    /// Sings `samples` at an exercise with one note and stops if it has not succeeded.
    private func sing(
        _ samples: [Float], at target: Int, sampleRate: Double, green: Double = 20
    ) throws -> Outcome {
        var settings = TrainerSettings()
        settings.thresholds = Thresholds(green: green, red: max(green, 50))
        let config = AnalysisConfig.forSampleRate(sampleRate)
        let analyzer = PitchAnalyzer(
            ring: SampleRingBuffer(capacity: 1), sampleRate: sampleRate, gate: settings.gate, config: config
        )
        var engine = ExerciseEngine(
            steps: [Step(rule: .note(midi: target))],
            settings: settings,
            frameDuration: Double(config.hopSize) / sampleRate
        )
        engine.startListening()
        samples.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: 512) {
                let chunk = UnsafeBufferPointer(rebasing: buffer[start..<min(start + 512, buffer.count)])
                for frame in analyzer.process(chunk) {
                    engine.add(frame)
                }
            }
        }
        engine.stop()
        let attempt = try #require(engine.attempts.first)
        return Outcome(succeeded: attempt.end == .success, attempt: attempt)
    }

    /// A tone with a time-varying fundamental; `partials[0]` is its amplitude.
    private func tone(
        seconds: Double, sampleRate: Double, partials: [Double] = [0.4], midi: (Double) -> Double
    ) -> [Float] {
        var phase = 0.0
        return (0..<Int(seconds * sampleRate)).map { index in
            phase += 2 * Double.pi * PitchMath.hz(fromMidi: midi(Double(index) / sampleRate)) / sampleRate
            let value = partials.enumerated().reduce(0) { $0 + $1.element * sin(Double($1.offset + 1) * phase) }
            // Hard clipping, as in a real converter.
            return Float(min(1, max(-1, value)))
        }
    }

    @Test(arguments: sampleRates)
    func aGlideThroughTheTargetIsNotAHit(sampleRate: Double) throws {
        let glide = tone(seconds: 1, sampleRate: sampleRate) { 55 + 4 * $0 }  // G3 to B3
        #expect(try !sing(glide, at: Self.a3, sampleRate: sampleRate).succeeded)
    }

    /// The second harmonic is twice as strong as the fundamental: never a hit an octave up.
    @Test(arguments: sampleRates)
    func aStrongHarmonicIsNotTheNote(sampleRate: Double) throws {
        let samples = tone(seconds: 1, sampleRate: sampleRate, partials: [0.25, 0.5]) { _ in Double(Self.a3) }
        #expect(try !sing(samples, at: Self.a4, sampleRate: sampleRate).succeeded)

        let atA3 = try sing(samples, at: Self.a3, sampleRate: sampleRate)
        #expect(atA3.succeeded || atA3.attempt.stats.validFrames == 0)
    }

    @Test(arguments: sampleRates)
    func noiseAndSilenceAreNoSignal(sampleRate: Double) throws {
        var state: UInt64 = 7
        let noise = (0..<Int(2 * sampleRate)).map { _ -> Float in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 23) - 1
        }
        let silence = [Float](repeating: 0, count: noise.count)
        for samples in [noise, silence] {
            let outcome = try sing(samples, at: Self.a3, sampleRate: sampleRate)
            #expect(!outcome.succeeded)
            #expect(outcome.attempt.stats.validFrames == 0)
        }
    }

    @Test(arguments: sampleRates)
    func clippingIsFlaggedAndNeverHidesAWrongNote(sampleRate: Double) throws {
        let samples = tone(seconds: 1, sampleRate: sampleRate, partials: [3]) { _ in Double(Self.b3) }
        #expect(try !sing(samples, at: Self.a3, sampleRate: sampleRate).succeeded)

        let atB3 = try sing(samples, at: Self.b3, sampleRate: sampleRate)
        #expect(atB3.attempt.frames.allSatisfy { $0.frame.isClipped })
    }

    /// ±30 cents at 5.5 Hz: the distribution is graded, the vibrato is not smoothed away.
    @Test(arguments: sampleRates)
    func vibrato(sampleRate: Double) throws {
        let samples = tone(seconds: 3, sampleRate: sampleRate) {
            Double(Self.a3) + 0.3 * sin(2 * Double.pi * 5.5 * $0)
        }
        #expect(try sing(samples, at: Self.a3, sampleRate: sampleRate, green: 50).succeeded)

        let strict = try sing(samples, at: Self.a3, sampleRate: sampleRate, green: 10)
        #expect(!strict.succeeded)
        #expect(abs(try #require(strict.attempt.stats.medianSignedCents)) <= 5)
    }

    /// A3 cut off by B3 counts only if A3 lasted long enough.
    @Test(arguments: sampleRates, [(0.2, false), (0.35, false), (0.6, true)])
    func aNoteChangeMidway(sampleRate: Double, hold: (seconds: Double, succeeds: Bool)) throws {
        let samples = tone(seconds: hold.seconds + 1, sampleRate: sampleRate) {
            Double($0 < hold.seconds ? Self.a3 : Self.b3)
        }
        #expect(try sing(samples, at: Self.a3, sampleRate: sampleRate).succeeded == hold.succeeds)
    }
}
