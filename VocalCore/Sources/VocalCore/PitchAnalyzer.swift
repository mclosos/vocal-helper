import Foundation
import os

public struct AnalysisConfig: Sendable, Equatable {
    public var windowSize: Int
    public var hopSize: Int

    public init(windowSize: Int, hopSize: Int) {
        self.windowSize = windowSize
        self.hopSize = hopSize
    }

    /// The smallest power of two holding two periods of `minHz`, but at least 2048; hop is a quarter of it.
    public static func forSampleRate(_ sampleRate: Double, minHz: Double = 65) -> AnalysisConfig {
        let twoPeriods = 2 * Int((sampleRate / minHz).rounded(.up))
        var windowSize = 2048
        while windowSize < twoPeriods { windowSize <<= 1 }
        return AnalysisConfig(windowSize: windowSize, hopSize: windowSize / 4)
    }
}

/// Receives every chunk of raw samples the analyzer consumes, on the analysis worker.
public typealias SampleSink = @Sendable (UnsafeBufferPointer<Float>) -> Void

/// Turns the samples in a ring buffer into pitch frames over a sliding window.
///
/// `@unchecked Sendable`: the detector and window state are touched only by the single worker task
/// (`frames()` starts at most one); the task handle and the sink are behind locks.
public final class PitchAnalyzer: @unchecked Sendable {
    private let ring: SampleRingBuffer
    private let sampleRate: Double
    private let gate: SignalGate
    private let config: AnalysisConfig
    private let detector: YINDetector
    private(set) var window: [Float]
    private var filled = 0
    private var totalSamples = 0
    private let worker = OSAllocatedUnfairLock<(started: Bool, task: Task<Void, Never>?)>(
        initialState: (false, nil)
    )

    private let sink = OSAllocatedUnfairLock<SampleSink?>(initialState: nil)

    /// `config` must be sized for `gate.minHz`, see `AnalysisConfig.forSampleRate`.
    public init(ring: SampleRingBuffer, sampleRate: Double, gate: SignalGate, config: AnalysisConfig) {
        precondition(config.hopSize > 0 && config.hopSize <= config.windowSize, "Invalid analysis configuration")
        self.ring = ring
        self.sampleRate = sampleRate
        self.gate = gate
        self.config = config
        // Search an octave above the gate's range: otherwise a tone just above it is reported,
        // with full confidence, an octave lower. The gate rejects what is found up there.
        detector = YINDetector(windowSize: config.windowSize, minHz: gate.minHz, maxHz: 2 * gate.maxHz)
        window = [Float](repeating: 0, count: config.windowSize)
    }

    /// Starts the worker. The stream ends on `stop()`. An analyzer runs once: later calls return an empty stream.
    public func frames() -> AsyncStream<PitchFrame> {
        // A bounded buffer, so that a stalled consumer cannot grow memory.
        let (stream, continuation) = AsyncStream.makeStream(
            of: PitchFrame.self,
            bufferingPolicy: .bufferingNewest(256)
        )
        worker.withLock { worker in
            guard !worker.started else {
                continuation.finish()
                return
            }
            worker.started = true
            let task = Task.detached(priority: .userInitiated) { [self] in
                await run(yieldingTo: continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
            worker.task = task
        }
        return stream
    }

    /// Once this returns, the previous sink is not running and will not be called again.
    public func setSink(_ newSink: SampleSink?) {
        sink.withLock { $0 = newSink }
    }

    /// Safe to call more than once.
    public func stop() {
        worker.withLock { worker in
            worker.started = true
            worker.task?.cancel()
            worker.task = nil
        }
    }

    private func run(yieldingTo continuation: AsyncStream<PitchFrame>.Continuation) async {
        var chunk = [Float](repeating: 0, count: config.hopSize)
        while !Task.isCancelled {
            let count = chunk.withUnsafeMutableBufferPointer { buffer in
                buffer.baseAddress.map { ring.read(into: $0, count: buffer.count) } ?? 0
            }
            if count == 0 {
                do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
                continue
            }
            for frame in chunk.withUnsafeBufferPointer({ process(UnsafeBufferPointer(rebasing: $0[0..<count])) }) {
                continuation.yield(frame)
            }
        }
    }

    /// Consumes samples and returns a frame for every completed hop. Internal for tests.
    func process(_ samples: UnsafeBufferPointer<Float>) -> [PitchFrame] {
        sink.withLockUnchecked { $0?(samples) }
        var frames: [PitchFrame] = []
        var consumed = 0
        while consumed < samples.count {
            let count = min(config.windowSize - filled, samples.count - consumed)
            window.replaceSubrange(filled..<filled + count, with: samples[consumed..<consumed + count])
            filled += count
            consumed += count
            totalSamples += count
            guard filled == config.windowSize else { break }

            let timestamp = Double(totalSamples) / sampleRate
            frames.append(window.withUnsafeBufferPointer { window in
                let estimate = detector.estimate(window, sampleRate: sampleRate)
                return gate.makeFrame(window: window, estimate: estimate, timestamp: timestamp)
            })
            // Keep the overlap for the next hop.
            window.withUnsafeMutableBufferPointer { buffer in
                if let base = buffer.baseAddress {
                    base.update(from: base + config.hopSize, count: config.windowSize - config.hopSize)
                }
            }
            filled -= config.hopSize
        }
        return frames
    }
}
