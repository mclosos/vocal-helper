import Foundation
import Testing
@testable import VocalCore

struct SignalGateTests {
    /// 220 Hz sine at 48 kHz, hard-clipped to -1...1 like a real converter.
    private func sine(amplitude: Float) -> [Float] {
        (0..<2048).map { index in
            let value = amplitude * Float(sin(2 * Double.pi * 220 * Double(index) / 48000))
            return min(1, max(-1, value))
        }
    }

    private func frame(amplitude: Float, estimate: PitchEstimate?) -> PitchFrame {
        sine(amplitude: amplitude).withUnsafeBufferPointer {
            SignalGate().makeFrame(window: $0, estimate: estimate, timestamp: 1)
        }
    }

    @Test func cleanToneIsValid() {
        let samples = sine(amplitude: 0.5)
        let detector = YINDetector(windowSize: samples.count)
        let result = samples.withUnsafeBufferPointer {
            SignalGate().makeFrame(window: $0, estimate: detector.estimate($0, sampleRate: 48000), timestamp: 1)
        }
        #expect(result.isValid)
        #expect(!result.isClipped)
        #expect(result.timestamp == 1)
    }

    @Test(arguments: [
        (Float(0.003), 220.0, 0.99),  // too quiet
        (Float(0.5), 220.0, 0.5),     // low confidence
        (Float(0.5), 40.0, 0.99),     // below the range
        (Float(0.5), 1500.0, 0.99),   // above the range
    ])
    func rejected(amplitude: Float, hz: Double, confidence: Double) {
        let estimate = PitchEstimate(hz: hz, confidence: confidence)
        #expect(!frame(amplitude: amplitude, estimate: estimate).isValid)
    }

    @Test func noEstimateIsInvalid() {
        let result = frame(amplitude: 0.5, estimate: nil)
        #expect(!result.isValid)
        #expect(result.hz == nil)
    }

    @Test func clippingIsFlagged() {
        #expect(frame(amplitude: 1.2, estimate: nil).isClipped)
    }
}
