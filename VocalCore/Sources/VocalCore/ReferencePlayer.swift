import AVFAudio
import os

/// Plays reference tones on its own output-only engine, unrelated to the microphone input.
@MainActor
public final class ReferencePlayer {
    private var isPlaying = false
    /// Why the last playback was silent or cut off; `nil` if it could be heard in full.
    public private(set) var lastError: String?

    private var engine: AVAudioEngine?
    private let player = AVAudioPlayerNode()
    private var configurationObserver: Task<Void, Never>?
    /// Bumped by every `play`, `playSequence` and `stop`; a sequence ends once it is superseded.
    private var session = 0
    private var noteCount = 0
    private let cutOffMessage = "The output device changed while the tone was playing"
    private let log = Logger(subsystem: "local.vocalhelper", category: "ReferencePlayer")

    public init() {}

    /// Returns once the tone has been heard, or has been stopped, cancelled or cut off; see `lastError`.
    public func play(midi: Int, a4: Double, volume: Float, duration: TimeInterval) async {
        let current = begin()
        await playNote(midi: midi, a4: a4, volume: volume, duration: duration)
        finish(current)
    }

    public func playSequence(
        _ midis: [Int],
        a4: Double,
        volume: Float,
        noteDuration: TimeInterval,
        gap: TimeInterval = 0.3
    ) async {
        let current = begin()
        for (index, midi) in midis.enumerated() {
            if index > 0 {
                try? await Task.sleep(for: .seconds(gap))
            }
            guard current == session, !Task.isCancelled, lastError == nil else { break }
            await playNote(midi: midi, a4: a4, volume: volume, duration: noteDuration)
        }
        finish(current)
    }

    public func stop() {
        session += 1
        isPlaying = false
        // Also fires the completion handler of a scheduled buffer.
        player.stop()
    }

    private func begin() -> Int {
        stop()
        lastError = nil
        isPlaying = true
        return session
    }

    private func finish(_ finished: Int) {
        if finished == session {
            isPlaying = false
        }
    }

    private func playNote(midi: Int, a4: Double, volume: Float, duration: TimeInterval) async {
        guard !Task.isCancelled, let format = startEngine() else { return }
        let samples = ToneSynth.render(
            hz: PitchMath.hz(fromMidi: Double(midi), a4: a4),
            duration: duration,
            sampleRate: format.sampleRate
        )
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0]
        else {
            fail("Cannot prepare the tone")
            return
        }
        buffer.frameLength = buffer.frameCapacity
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress { channel.update(from: base, count: source.count) }
        }

        player.volume = volume
        let playing = session
        noteCount += 1
        let note = noteCount
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Self.schedule(buffer, on: player, resuming: continuation)
                player.play()
            }
        } onCancel: {
            Task { @MainActor in
                // A later note must not be cut off by an old cancellation.
                if note == self.noteCount { self.stop() }
            }
        }
        // A device change stops the engine, which ends the buffer early, possibly before the notification.
        if playing == session, !Task.isCancelled, engine?.isRunning != true {
            fail(cutOffMessage)
        }
    }

    /// Built outside the main actor: the completion handler runs on an audio thread.
    private nonisolated static func schedule(
        _ buffer: AVAudioPCMBuffer,
        on player: AVAudioPlayerNode,
        resuming continuation: CheckedContinuation<Void, Never>
    ) {
        player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { _ in
            continuation.resume()
        }
    }

    /// Starts the output engine on first use and after a device change. Returns the player format.
    private func startEngine() -> AVAudioFormat? {
        if let engine, engine.isRunning {
            return player.outputFormat(forBus: 0)
        }
        discardEngine()

        let engine = AVAudioEngine()
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        else {
            fail("No output device")
            return nil
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            fail("Cannot start the output: \(error.localizedDescription)")
            engine.detach(player)
            return nil
        }
        self.engine = engine
        observeConfigurationChanges(of: engine)
        return format
    }

    private func fail(_ message: String) {
        lastError = message
        log.error("\(message)")
    }

    private func discardEngine() {
        configurationObserver?.cancel()
        configurationObserver = nil
        player.stop()
        engine?.detach(player)
        engine?.stop()
        engine = nil
    }

    /// A stopped engine may never report the buffer as played, so end the playback explicitly.
    private func observeConfigurationChanges(of engine: AVAudioEngine) {
        let changes = NotificationCenter.default
            .notifications(named: .AVAudioEngineConfigurationChange, object: engine)
            .map { _ in () }
        configurationObserver = Task { [weak self] in
            for await _ in changes {
                guard !Task.isCancelled, let self else { return }
                if self.isPlaying {
                    self.fail(self.cutOffMessage)
                }
                self.stop()
                self.discardEngine()
                return
            }
        }
    }
}
