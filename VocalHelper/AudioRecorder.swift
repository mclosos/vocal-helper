import AVFAudio

/// Writes raw mono samples to a Float32 CAF file.
///
/// `@unchecked Sendable`: `write` is only called by the analyzer's sink, which runs one call at a time.
/// That is the analysis worker, never the audio callback.
final class AudioRecorder: @unchecked Sendable {
    private let file: AVAudioFile
    private let onError: @Sendable (String) -> Void
    private var failed = false

    init(url: URL, sampleRate: Double, onError: @escaping @Sendable (String) -> Void) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        self.onError = onError
    }

    /// The first failure ends the recording; training goes on.
    func write(_ samples: UnsafeBufferPointer<Float>) {
        guard !failed, !samples.isEmpty, let base = samples.baseAddress,
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = buffer.floatChannelData?[0]
        else { return }
        buffer.frameLength = buffer.frameCapacity
        channel.update(from: base, count: samples.count)
        do {
            try file.write(from: buffer)
        } catch {
            failed = true
            onError(error.localizedDescription)
        }
    }
}
