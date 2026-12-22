import Foundation
import Observation
import VocalCore

/// Wires audio input, analysis and UI state together. Views read only this.
@MainActor
@Observable
final class TrainerModel {
    struct Display: Equatable {
        var hz: Double?
        var noteName: String?
        var centsToNearest: Double?
        /// Microphone level on a decibel scale, 0...1.
        var level: Float = 0
    }

    private(set) var audioState = AudioInputState.stopped
    private(set) var display = Display()
    /// Channels of the current input device; kept while stopped so the picker stays usable.
    private(set) var channelCount = 1
    var settings: TrainerSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings)
            // Also in error states, so that a later automatic restart uses the new channel.
            if settings.inputChannel != oldValue.inputChannel, audioState != .stopped { start() }
        }
    }
    /// Set while the chosen channel does not exist on the device and the first one is used instead.
    var unavailableChannel: Int? {
        guard case let .running(_, _, channel) = audioState, channel != settings.inputChannel else { return nil }
        return settings.inputChannel
    }

    private let store = SettingsStore()
    private let input = AudioInput()
    private var analyzer: PitchAnalyzer?
    private var frameTask: Task<Void, Never>?
    private var smoother = MedianSmoother()
    private var lastPublished = -TimeInterval.infinity
    /// UI refresh period; analysis itself runs on every hop.
    private let publishInterval: TimeInterval = 0.033

    init() {
        settings = store.load()
        input.onStateChange = { [weak self] state in
            self?.audioStateChanged(to: state)
        }
    }

    func start() {
        Task { await input.start(channel: settings.inputChannel) }
    }

    func stop() {
        input.stop()
    }

    private func audioStateChanged(to state: AudioInputState) {
        audioState = state
        stopAnalysis()
        guard case let .running(sampleRate, channelCount, _) = state else { return }
        self.channelCount = channelCount

        let analyzer = PitchAnalyzer(
            ring: input.ring,
            sampleRate: sampleRate,
            gate: settings.gate,
            config: .forSampleRate(sampleRate, minHz: settings.gate.minHz)
        )
        self.analyzer = analyzer
        let frames = analyzer.frames()
        frameTask = Task { [weak self] in
            for await frame in frames {
                guard !Task.isCancelled else { return }
                self?.handle(frame)
            }
        }
    }

    private func stopAnalysis() {
        frameTask?.cancel()
        frameTask = nil
        analyzer?.stop()
        analyzer = nil
        smoother.reset()
        lastPublished = -.infinity
        display = Display()
    }

    private func handle(_ frame: PitchFrame) {
        // The smoother sees every frame; only publishing is throttled.
        let hz = smoother.add(frame.isValid ? frame.hz : nil)
        guard frame.timestamp - lastPublished >= publishInterval else { return }
        lastPublished = frame.timestamp

        var display = Display(hz: hz, level: Self.level(rms: frame.rms))
        if let hz {
            let midi = PitchMath.nearestMidi(toHz: hz)
            display.noteName = PitchMath.noteName(midi: midi)
            display.centsToNearest = PitchMath.cents(hz, relativeTo: PitchMath.hz(fromMidi: Double(midi)))
        }
        self.display = display
    }

    /// Maps -60...0 dBFS to 0...1.
    private static func level(rms: Float) -> Float {
        guard rms > 0 else { return 0 }
        return min(1, max(0, (20 * log10(rms) + 60) / 60))
    }
}
