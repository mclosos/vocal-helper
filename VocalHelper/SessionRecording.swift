import Foundation
import VocalCore

/// The raw audio files of one session. A new part starts after every audio restart,
/// so that nothing has to be resampled.
@MainActor
final class SessionRecording {
    private let storage = Storage()
    private let report: (String) -> Void
    private var recorder: AudioRecorder?
    private var analyzer: PitchAnalyzer?
    private var files: [String] = []
    private var failed = false

    init(reportingProblemsTo report: @escaping (String) -> Void) {
        self.report = report
    }

    /// Writes what `analyzer` consumes, unless it already does.
    func start(sessionID: UUID, analyzer: PitchAnalyzer, sampleRate: Double) {
        guard recorder == nil, !failed else { return }
        let suffix = files.isEmpty ? "" : "-\(files.count + 1)"
        let name = "\(sessionID.uuidString)\(suffix).caf"
        do {
            let recorder = try AudioRecorder(url: storage.audioURL(named: name), sampleRate: sampleRate) {
                [weak self] message in
                Task { @MainActor in self?.fail(message) }
            }
            self.recorder = recorder
            self.analyzer = analyzer
            files.append(name)
            analyzer.setSink { recorder.write($0) }
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Ends the current part.
    func pause() {
        analyzer?.setSink(nil)
        analyzer = nil
        recorder = nil
    }

    /// Ends the session: returns the first file to note in its record,
    /// or deletes the files of a session that is not kept.
    func finish(keeping: Bool) -> String? {
        pause()
        defer {
            files = []
            failed = false
        }
        guard keeping else {
            storage.deleteAudio(named: files)
            return nil
        }
        return files.first
    }

    private func fail(_ message: String) {
        failed = true
        pause()
        report("Recording stopped: \(message)")
    }
}
