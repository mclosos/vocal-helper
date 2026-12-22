import Testing
@testable import VocalCore

/// Spec §8: median error of at most 5 cents on clean stable tones across the working range.
struct DetectorAccuracyTests {
    private static let sampleRates = [44100.0, 48000.0]

    @Test(arguments: sampleRates, Waveform.allCases)
    func everySemitoneOfTheWorkingRange(sampleRate: Double, waveform: Waveform) {
        for midi in 36...83 {
            expectAccurate(PitchMath.hz(fromMidi: Double(midi)), sampleRate: sampleRate, waveform: waveform)
        }
    }

    /// Off-grid pitches, to show the detector does not stick to semitones.
    @Test(arguments: sampleRates, Waveform.allCases)
    func detunedNotesFromB2ToE4(sampleRate: Double, waveform: Waveform) {
        for midi in 47...64 {
            for offset in [13.0, -27.0] {
                let hz = PitchMath.hz(fromMidi: Double(midi) + offset / 100)
                expectAccurate(hz, sampleRate: sampleRate, waveform: waveform)
            }
        }
    }

    private func expectAccurate(
        _ hz: Double,
        sampleRate: Double,
        waveform: Waveform,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let windowSize = 2048
        let hop = 512
        let samples = signal(hz, sampleRate: sampleRate, seconds: 0.5, waveform: waveform)
        let detector = YINDetector(windowSize: windowSize)

        let errors = samples.withUnsafeBufferPointer { buffer in
            stride(from: 0, through: buffer.count - windowSize, by: hop).map { start -> Double in
                let window = UnsafeBufferPointer(rebasing: buffer[start..<start + windowSize])
                guard let estimate = detector.estimate(window, sampleRate: sampleRate) else { return .infinity }
                return abs(PitchMath.cents(estimate.hz, relativeTo: hz))
            }
        }

        let median = errors.sorted()[errors.count / 2]
        let worst = errors.max() ?? .infinity
        #expect(median <= 5, "\(hz) Hz: median error \(median) cents", sourceLocation: sourceLocation)
        #expect(worst <= 600, "\(hz) Hz: octave error, \(worst) cents", sourceLocation: sourceLocation)
    }
}
