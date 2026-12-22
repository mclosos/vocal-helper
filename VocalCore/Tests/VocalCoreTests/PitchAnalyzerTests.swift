import Foundation
import os
import Testing
@testable import VocalCore

struct PitchAnalyzerTests {
    private func sine(count: Int) -> [Float] {
        (0..<count).map { Float(0.4 * sin(2 * Double.pi * 220 * Double($0) / 48000)) }
    }

    private func makeAnalyzer(ring: SampleRingBuffer) -> PitchAnalyzer {
        PitchAnalyzer(ring: ring, sampleRate: 48000, gate: SignalGate(), config: .forSampleRate(48000))
    }

    @Test(arguments: [(44100.0, 2048, 512), (48000.0, 2048, 512), (96000.0, 4096, 1024)])
    func configForSampleRate(sampleRate: Double, window: Int, hop: Int) {
        #expect(AnalysisConfig.forSampleRate(sampleRate) == AnalysisConfig(windowSize: window, hopSize: hop))
    }

    @Test(arguments: [1300.0, 1500, 2200])
    func aToneAboveTheRangeIsNoSignal(hz: Double) {
        let analyzer = makeAnalyzer(ring: SampleRingBuffer(capacity: 1))
        let samples = (0..<4800).map { Float(0.4 * sin(2 * Double.pi * hz * Double($0) / 48000)) }
        let frames = samples.withUnsafeBufferPointer { analyzer.process($0) }
        #expect(!frames.isEmpty)
        #expect(frames.allSatisfy { !$0.isValid })
    }

    /// C2 flat and B5 sharp by half a semitone, at the extreme tunings.
    @Test(arguments: [400.0, 430, 440, 480], [35.5, 83.5])
    func theOuterKeysAreASignal(a4: Double, midi: Double) {
        let hz = PitchMath.hz(fromMidi: midi, a4: a4)
        let analyzer = makeAnalyzer(ring: SampleRingBuffer(capacity: 1))
        let samples = (0..<4800).map { Float(0.4 * sin(2 * Double.pi * hz * Double($0) / 48000)) }
        let frames = samples.withUnsafeBufferPointer { analyzer.process($0) }
        #expect(!frames.isEmpty)
        #expect(frames.allSatisfy { $0.isValid })
    }

    @Test func emitsAFramePerHop() {
        let analyzer = makeAnalyzer(ring: SampleRingBuffer(capacity: 1))
        let samples = sine(count: 48000)
        var frames: [PitchFrame] = []
        // Chunks of 480 are deliberately not a multiple of the hop.
        samples.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: buffer.count, by: 480) {
                frames += analyzer.process(UnsafeBufferPointer(rebasing: buffer[start..<start + 480]))
            }
        }

        // The first frame needs a full window, then one per hop (integer division).
        #expect(frames.count == (48000 - 2048) / 512 + 1)
        #expect(frames.first?.timestamp == 2048.0 / 48000)
        for (previous, next) in zip(frames, frames.dropFirst()) {
            #expect(abs(next.timestamp - previous.timestamp - 512.0 / 48000) < 1e-9)
        }
        let pitches = frames.compactMap(\.hz).sorted()
        #expect(abs(PitchMath.cents(pitches[pitches.count / 2], relativeTo: 220)) <= 5)
    }

    @Test func theSinkGetsExactlyTheConsumedSamples() {
        let analyzer = makeAnalyzer(ring: SampleRingBuffer(capacity: 1))
        let recorded = OSAllocatedUnfairLock(initialState: [Float]())
        analyzer.setSink { chunk in
            let copy = Array(chunk)
            recorded.withLock { $0 += copy }
        }
        let samples = sine(count: 3000)
        samples.withUnsafeBufferPointer { buffer in
            _ = analyzer.process(UnsafeBufferPointer(rebasing: buffer[0..<1000]))
            _ = analyzer.process(UnsafeBufferPointer(rebasing: buffer[1000..<3000]))
        }
        analyzer.setSink(nil)
        samples.withUnsafeBufferPointer { _ = analyzer.process($0) }
        #expect(recorded.withLock { $0 } == samples)
    }

    @Test func streamsFramesFromTheRingUntilStopped() async {
        let ring = SampleRingBuffer(capacity: 1 << 16)
        sine(count: 24000).withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { ring.write(base, count: buffer.count) }
        }
        let analyzer = makeAnalyzer(ring: ring)
        let expected = (24000 - 2048) / 512 + 1
        let timeout = Task {
            try await Task.sleep(for: .seconds(2))
            analyzer.stop()
        }

        var frames: [PitchFrame] = []
        for await frame in analyzer.frames() {
            frames.append(frame)
            if frames.count == expected { analyzer.stop() }
        }
        timeout.cancel()
        analyzer.stop()

        #expect(frames.count == expected)
        #expect(frames.allSatisfy { $0.isValid })
    }
}
