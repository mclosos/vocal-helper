import Foundation
import Testing
@testable import VocalCore

/// Spec §8: ten minutes without losing samples or keeping them.
struct LongRunTests {
    @Test func tenMinutesThroughTheRing() {
        let sampleRate = 48000.0
        let chunkSize = 512
        let config = AnalysisConfig.forSampleRate(sampleRate)
        let ring = SampleRingBuffer(capacity: 192_000)
        let analyzer = PitchAnalyzer(ring: ring, sampleRate: sampleRate, gate: SignalGate(), config: config)
        let total = Int(600 * sampleRate) / chunkSize * chunkSize

        var written = [Float](repeating: 0, count: chunkSize)
        var read = [Float](repeating: 0, count: chunkSize)
        var frameCount = 0
        var validCount = 0
        for start in stride(from: 0, to: total, by: chunkSize) {
            // One second of A3, then half a second of silence.
            for offset in 0..<chunkSize {
                let time = Double(start + offset) / sampleRate
                let isSinging = time.truncatingRemainder(dividingBy: 1.5) < 1
                written[offset] = isSinging ? Float(0.4 * sin(2 * Double.pi * 220 * time)) : 0
            }
            written.withUnsafeBufferPointer { buffer in
                if let base = buffer.baseAddress { ring.write(base, count: buffer.count) }
            }
            let count = read.withUnsafeMutableBufferPointer { buffer in
                buffer.baseAddress.map { ring.read(into: $0, count: buffer.count) } ?? 0
            }
            read.withUnsafeBufferPointer { buffer in
                let frames = analyzer.process(UnsafeBufferPointer(rebasing: buffer[0..<count]))
                frameCount += frames.count
                validCount += frames.count { $0.isValid }
            }
        }

        #expect(ring.droppedSampleCount == 0)
        #expect(ring.availableToRead == 0)
        #expect(frameCount == (total - config.windowSize) / config.hopSize + 1)
        #expect(validCount > frameCount / 2)
        // The window is the analyzer's only sample storage, and it has not grown.
        #expect(analyzer.window.count == config.windowSize)
    }
}
