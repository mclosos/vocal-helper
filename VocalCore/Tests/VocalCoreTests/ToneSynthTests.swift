import Testing
@testable import VocalCore

struct ToneSynthTests {
    @Test(arguments: [(44100.0, 44100), (48000.0, 48000)])
    func lengthAndEnvelope(sampleRate: Double, count: Int) throws {
        let samples = ToneSynth.render(hz: 220, duration: 1, sampleRate: sampleRate)
        #expect(samples.count == count)
        #expect(abs(try #require(samples.first)) < 1e-6)
        #expect(abs(try #require(samples.last)) < 1e-6)
        #expect((samples.map { abs($0) }.max() ?? 0) <= 0.5 + 1e-6)
    }

    /// A3, B2 and E4.
    @Test(arguments: [57, 47, 64])
    func detectorReadsTheTargetPitch(midi: Int) throws {
        let hz = PitchMath.hz(fromMidi: Double(midi))
        let samples = ToneSynth.render(hz: hz, duration: 0.5, sampleRate: 48000)
        let middle = Array(samples[12000..<14048])
        let detector = YINDetector(windowSize: middle.count)
        let estimate = try #require(middle.withUnsafeBufferPointer { detector.estimate($0, sampleRate: 48000) })
        #expect(abs(PitchMath.cents(estimate.hz, relativeTo: hz)) <= 5)
    }

    @Test func attackDoesNotClick() {
        let samples = ToneSynth.render(hz: 220, duration: 1, sampleRate: 48000)
        func largestStep(_ range: Range<Int>) -> Float {
            range.map { abs(samples[$0 + 1] - samples[$0]) }.max() ?? 0
        }
        #expect(largestStep(0..<960) <= largestStep(12000..<36000) * 1.5)
    }
}
