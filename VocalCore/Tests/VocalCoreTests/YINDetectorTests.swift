import Foundation
import Testing
@testable import VocalCore

struct YINDetectorTests {
    private let windowSize = 2048

    /// Sum of sine harmonics; `amplitudes[0]` is the fundamental.
    private func tone(_ hz: Double, sampleRate: Double, amplitudes: [Double] = [1]) -> [Float] {
        (0..<windowSize).map { index in
            let phase = 2 * Double.pi * hz * Double(index) / sampleRate
            let value = amplitudes.enumerated().reduce(0) { $0 + $1.element * sin(Double($1.offset + 1) * phase) }
            return Float(0.4 * value)
        }
    }

    private func estimate(_ samples: [Float], sampleRate: Double) -> PitchEstimate? {
        let detector = YINDetector(windowSize: windowSize)
        return samples.withUnsafeBufferPointer { detector.estimate($0, sampleRate: sampleRate) }
    }

    @Test(arguments: [
        (440.0, 48000.0), (123.47, 44100.0), (329.63, 44100.0),
    ])
    func sine(hz: Double, sampleRate: Double) throws {
        let result = try #require(estimate(tone(hz, sampleRate: sampleRate), sampleRate: sampleRate))
        #expect(abs(PitchMath.cents(result.hz, relativeTo: hz)) <= 5)
        #expect(result.confidence >= 0.9)
    }

    @Test func harmonicsDoNotCauseOctaveError() throws {
        let samples = tone(220, sampleRate: 48000, amplitudes: [1, 0.6, 0.4])
        let result = try #require(estimate(samples, sampleRate: 48000))
        #expect(abs(PitchMath.cents(result.hz, relativeTo: 220)) <= 5)
    }

    @Test func silenceHasNoEstimate() {
        #expect(estimate([Float](repeating: 0, count: windowSize), sampleRate: 48000) == nil)
    }

    @Test func noiseIsNotConfident() {
        // Linear congruential generator, so the noise is the same on every run.
        var state: UInt64 = 42
        let noise = (0..<windowSize).map { _ -> Float in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 23) - 1
        }
        let result = estimate(noise, sampleRate: 48000)
        #expect((result?.confidence ?? 0) < 0.5)
    }
}
