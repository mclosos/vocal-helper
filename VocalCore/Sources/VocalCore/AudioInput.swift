import AVFAudio
#if os(macOS)
import CoreAudio
#endif

public enum AudioInputState: Sendable, Equatable {
    case stopped
    case permissionDenied
    case noInputDevice
    /// The device in use went away. Capture does not move to another one until asked to.
    case deviceDisconnected(name: String)
    case running(sampleRate: Double, channelCount: Int, channel: Int, device: String)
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
    #if os(macOS)
    /// The device being captured.
    private var device: (id: AudioObjectID, name: String)?
    #endif
    /// Bumped by `start` and `stop`, so that a permission prompt answered late does not start a stale session.
    private var session = 0

    public init() {
        #if os(macOS)
        AudioDevices.observeDeviceList { [weak self] in
            MainActor.assumeIsolated { _ = self?.reportDisconnection() }
        }
        #endif
    }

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
        #if os(macOS)
        device = nil
        #endif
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

        // The receiver reads one Float32 buffer per channel.
        guard format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            state = .failed("Unsupported input format")
            return
        }

        ring.reset()
        // A sink node rather than a tap: taps deliver 100 ms at a time at best, which is too slow for live feedback.
        let sink = AVAudioSinkNode(receiverBlock: Self.makeReceiver(ring: ring, channel: channel))
        engine.attach(sink)
        engine.connect(input, to: sink, format: format)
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
        #if os(macOS)
        device = AudioDevices.defaultInputID().map { ($0, AudioDevices.name(of: $0) ?? "Input device") }
        let deviceName = device?.name ?? "Input device"
        #else
        let deviceName = "Input device"
        #endif
        state = .running(
            sampleRate: format.sampleRate, channelCount: channelCount, channel: channel, device: deviceName
        )
    }

    private func close() {
        configurationObserver?.cancel()
        configurationObserver = nil
        engine?.stop()
        engine = nil
    }

    /// The device or its format changed: rebuild the graph and report the new format.
    private func restart() {
        close()
        // Reported first, so that the consumer stops reading before the ring is reset.
        state = .stopped
        let current = session
        Task {
            // The device list can lag behind the engine; opening at once could move to another device unnoticed.
            try? await Task.sleep(for: .milliseconds(500))
            guard current == session, !reportDisconnection() else { return }
            open()
        }
    }

    /// Stops capturing and says so if the device in use is gone.
    private func reportDisconnection() -> Bool {
        #if os(macOS)
        guard let device, !AudioDevices.allIDs().contains(device.id) else { return false }
        session += 1
        close()
        self.device = nil
        state = .deviceDisconnected(name: device.name)
        return true
        #else
        return false
        #endif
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
    private nonisolated static func makeReceiver(
        ring: SampleRingBuffer,
        channel: Int
    ) -> AVAudioSinkNodeReceiverBlock {
        { _, frameCount, inputData in
            // Only copy the samples out: no allocation, locks, logging or UI here.
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
            guard let index = channelIndex(channel, channelCount: buffers.count),
                  let samples = buffers[index].mData
            else { return noErr }
            ring.write(samples.assumingMemoryBound(to: Float.self), count: Int(frameCount))
            return noErr
        }
    }
}
