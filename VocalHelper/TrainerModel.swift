import Foundation
import Observation
import VocalCore

enum TrainerMode {
    case single
}

/// Wires audio input, analysis, the reference player and the exercise together. Views read only this.
@MainActor
@Observable
final class TrainerModel {
    struct Display: Equatable {
        var hz: Double?
        var noteName: String?
        var detectedMidi: Int?
        /// Smoothed, relative to the target.
        var cents: Double?
        /// Linear RMS.
        var level: Float = 0
        var isClipped = false
    }

    private(set) var audioState = AudioInputState.stopped
    private(set) var display = Display()
    /// Channels of the current input device; kept while stopped so the picker stays usable.
    private(set) var channelCount = 1
    private(set) var mode = TrainerMode.single
    private(set) var selectedMidi = 57
    private(set) var phase = ExercisePhase.idle
    /// The last attempt at the current target.
    private(set) var lastAttempt: Attempt?

    var settings: TrainerSettings {
        didSet { settingsChanged(from: oldValue) }
    }
    /// Set while the chosen channel does not exist on the device and the first one is used instead.
    var unavailableChannel: Int? {
        guard case let .running(_, _, channel) = audioState, channel != settings.inputChannel else { return nil }
        return settings.inputChannel
    }

    private let store = SettingsStore()
    private let input = AudioInput()
    private let referencePlayer = ReferencePlayer()
    private var analyzer: PitchAnalyzer?
    private var frameTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    /// Changes on every frame, so views observe `phase` and `lastAttempt` instead.
    @ObservationIgnored private var engine: ExerciseEngine
    private var smoother = MedianSmoother()
    private var clippedSinceLastPublish = false
    private var lastPublished = -TimeInterval.infinity
    /// UI refresh period; analysis and grading run on every hop.
    private let publishInterval: TimeInterval = 0.033

    init() {
        let settings = store.load()
        self.settings = settings
        engine = Self.makeEngine(midi: 57, settings: settings, frameDuration: 512.0 / 48000)
        selectTarget(settings.clampedToKeyboard(selectedMidi))
        input.onStateChange = { [weak self] state in
            self?.audioStateChanged(to: state)
        }
    }

    // MARK: - Actions

    /// A key was clicked: make it the target and play it.
    func select(_ midi: Int) {
        selectTarget(midi)
        playTarget()
    }

    func shiftTarget(by semitones: Int) {
        selectTarget(settings.clampedToKeyboard(selectedMidi + semitones))
    }

    /// Plays the target, then listens.
    func playTarget() {
        cancelPlayback()
        playbackTask = Task {
            await ensureInput()
            guard !Task.isCancelled else { return }
            updateEngine { $0.referenceStarted() }
            await referencePlayer.play(
                midi: selectedMidi,
                a4: settings.a4,
                volume: settings.referenceVolume,
                duration: settings.referenceDuration
            )
            guard !Task.isCancelled else { return }
            if isRunning {
                updateEngine { $0.referenceEnded() }
            } else {
                updateEngine { $0.stop() }
            }
        }
    }

    /// Listens without playing the reference.
    func startListening() {
        cancelPlayback()
        playbackTask = Task {
            await ensureInput()
            guard !Task.isCancelled, isRunning else { return }
            updateEngine { $0.startListening() }
        }
    }

    /// Ends the attempt and turns the microphone off.
    func stop() {
        cancelPlayback()
        updateEngine { $0.stop() }
        input.stop()
    }

    /// Starts a new attempt right away.
    func repeatStep() {
        updateEngine { $0.repeatCurrent() }
        startListening()
    }

    func retryAudio() {
        Task { await input.start(channel: settings.inputChannel) }
    }

    // MARK: - State

    private var isRunning: Bool {
        if case .running = audioState { true } else { false }
    }

    private func ensureInput() async {
        if !isRunning {
            await input.start(channel: settings.inputChannel)
        }
    }

    private func cancelPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        referencePlayer.stop()
    }

    private static func makeEngine(
        midi: Int,
        settings: TrainerSettings,
        frameDuration: TimeInterval
    ) -> ExerciseEngine {
        ExerciseEngine(
            steps: [Step(rule: .note(midi: midi))],
            settings: settings,
            frameDuration: frameDuration
        )
    }

    private func selectTarget(_ midi: Int) {
        guard midi != selectedMidi else { return }
        // A reference that is still playing belongs to the old target.
        cancelPlayback()
        selectedMidi = midi
        updateEngine {
            $0 = Self.makeEngine(midi: midi, settings: settings, frameDuration: $0.frameDuration)
        }
        display.cents = nil
    }

    private func updateEngine(_ change: (inout ExerciseEngine) -> Void) {
        change(&engine)
        if phase != engine.phase {
            phase = engine.phase
        }
        if lastAttempt?.id != engine.attempts.last?.id {
            lastAttempt = engine.attempts.last
        }
    }

    private func settingsChanged(from old: TrainerSettings) {
        guard settings != old else { return }
        store.save(settings)
        engine.settings = settings
        if settings.keyboardLowMidi != old.keyboardLowMidi || settings.keyboardHighMidi != old.keyboardHighMidi {
            selectTarget(settings.clampedToKeyboard(selectedMidi))
        }
        // Also in error states, so that a later automatic restart uses the new channel.
        if settings.inputChannel != old.inputChannel, audioState != .stopped {
            retryAudio()
        }
    }

    // MARK: - Audio

    private func audioStateChanged(to state: AudioInputState) {
        audioState = state
        stopAnalysis()
        // Timestamps restart with the analyzer, so a live attempt cannot continue.
        if phase == .listening {
            updateEngine { $0.stop() }
        }
        guard case let .running(sampleRate, channelCount, _) = state else { return }
        self.channelCount = channelCount

        let config = AnalysisConfig.forSampleRate(sampleRate, minHz: settings.gate.minHz)
        engine.frameDuration = Double(config.hopSize) / sampleRate
        let analyzer = PitchAnalyzer(ring: input.ring, sampleRate: sampleRate, gate: settings.gate, config: config)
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
        clippedSinceLastPublish = false
        lastPublished = -.infinity
        display = Display()
    }

    private func handle(_ frame: PitchFrame) {
        updateEngine { $0.add(frame) }

        // The reference must not show up as singing. The smoother sees every frame; publishing is throttled.
        let isSinging = frame.isValid && phase != .playingReference
        let hz = smoother.add(isSinging ? frame.hz : nil)
        clippedSinceLastPublish = clippedSinceLastPublish || frame.isClipped
        guard frame.timestamp - lastPublished >= publishInterval else { return }
        lastPublished = frame.timestamp

        var display = Display(hz: hz, level: frame.rms, isClipped: clippedSinceLastPublish)
        clippedSinceLastPublish = false
        if let hz {
            let midi = PitchMath.nearestMidi(toHz: hz, a4: settings.a4)
            display.detectedMidi = midi
            display.noteName = PitchMath.noteName(midi: midi)
            let target = PitchMath.hz(fromMidi: Double(selectedMidi), a4: settings.a4)
            display.cents = PitchMath.cents(hz, relativeTo: target)
        }
        self.display = display
    }
}
