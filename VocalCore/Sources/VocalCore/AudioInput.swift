import AVFAudio

public enum AudioInputState: Sendable, Equatable {
    case stopped
    case permissionDenied
    case noInputDevice
    case running(sampleRate: Double, channelCount: Int, channel: Int)
    case failed(String)
}

/// Captures one channel of the system input device into a ring buffer.
/// The input is never connected to the output, so there is no feedback path.
@MainActor
public final class AudioInput {
    /// About 2 s at 96 kHz.
    public let ring = SampleRingBuffer(capacity: 192_000)
    public private(set) var state = AudioInputState.stopped {
        didSet { onStateChange?(state) }
    }
    public var onStateChange: (@MainActor (AudioInputState) -> Void)?

    private var engine: AVAudioEngine?
    private var configurationObserver: Task<Void, Never>?
    private var requestedChannel = 0
    /// Bumped by `start` and `stop`, so that a permission prompt answered late does not start a stale session.
    private var session = 0

    public init() {}

    /// Asks for microphone permission if it is undetermined.
    public func start(channel: Int) async {
        stop()
        session += 1
        let current = session
        requestedChannel = channel

        let granted = switch AVAudioApplication.shared.recordPermission {
        case .granted: true
        case .undetermined: await AVAudioApplication.requestRecordPermission()
        default: false
        }
        guard current == session else { return }
        guard granted else {
            state = .permissionDenied
            return
        }
        open()
    }

    public func stop() {
        session += 1
        close()
        if state != .stopped {
            state = .stopped
        }
    }

    private func open() {
        // A fresh engine per session: an old one can keep reporting the previous device format.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let channelCount = Int(format.channelCount)
        guard format.sampleRate > 0,
              let channel = Self.channelIndex(requestedChannel, channelCount: channelCount)
        else {
            self.engine = engine
            observeConfigurationChanges(of: engine)
            state = .noInputDevice
            return
        }

        ring.reset()
        input.installTap(onBus: 0, bufferSize: 1024, format: nil, block: Self.makeTapBlock(ring: ring, channel: channel))
        self.engine = engine
        observeConfigurationChanges(of: engine)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            close()
            state = .failed(error.localizedDescription)
            return
        }
        state = .running(sampleRate: format.sampleRate, channelCount: channelCount, channel: channel)
    }

    private func close() {
        configurationObserver?.cancel()
        configurationObserver = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    /// The device or its format changed: rebuild the graph and report the new format.
    private func restart() {
        close()
        // Reported first, so that the consumer stops reading before the ring is reset.
        state = .stopped
        open()
    }

    private func observeConfigurationChanges(of engine: AVAudioEngine) {
        let changes = NotificationCenter.default
            .notifications(named: .AVAudioEngineConfigurationChange, object: engine)
            .map { _ in () }
        configurationObserver = Task { [weak self] in
            for await _ in changes {
                guard !Task.isCancelled else { return }
                self?.restart()
                return
            }
        }
    }

    /// Falls back to the first channel when the requested one does not exist.
    nonisolated static func channelIndex(_ requested: Int, channelCount: Int) -> Int? {
        guard channelCount > 0 else { return nil }
        return (0..<channelCount).contains(requested) ? requested : 0
    }

    /// Built outside the main actor: a closure formed in an isolated method would trap on the audio thread.
    private nonisolated static func makeTapBlock(ring: SampleRingBuffer, channel: Int) -> AVAudioNodeTapBlock {
        { buffer, _ in
            // Only copy the samples out: no allocation, locks, logging or UI here.
            guard let channels = buffer.floatChannelData,
                  let index = channelIndex(channel, channelCount: Int(buffer.format.channelCount))
            else { return }
            ring.write(channels[index], count: Int(buffer.frameLength))
        }
    }
}
