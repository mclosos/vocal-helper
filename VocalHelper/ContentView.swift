import SwiftUI
import VocalCore

struct ContentView: View {
    @State private var model = TrainerModel()

    var body: some View {
        VStack(spacing: 12) {
            AudioStatusView(state: model.audioState, retry: model.retryAudio)

            PianoView(
                lowMidi: model.settings.keyboardLowMidi,
                highMidi: model.settings.keyboardHighMidi,
                targets: [model.selectedMidi],
                detectedMidi: model.display.detectedMidi,
                resultByMidi: resultByMidi,
                onTap: model.select
            )
            .frame(height: 140)

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    Text(hint)
                        .font(.headline)
                    tuner
                    if let attempt = model.lastAttempt {
                        AttemptSummary(attempt: attempt, thresholds: model.settings.thresholds)
                    }
                    Text(status)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)

                ControlsPanel(model: model)
                    .frame(width: 320)
            }
        }
        .padding(16)
        .frame(minWidth: 860, minHeight: 620)
    }

    private var tuner: some View {
        TunerView(
            cents: model.display.cents,
            accuracy: model.settings.thresholds.classify(cents: model.display.cents),
            detectedNote: model.display.noteName,
            targetNote: PitchMath.noteName(midi: model.selectedMidi),
            hz: model.display.hz,
            level: model.display.level,
            isClipped: model.display.isClipped,
            thresholds: model.settings.thresholds
        )
    }

    private var resultByMidi: [Int: Accuracy] {
        guard let attempt = model.lastAttempt else { return [:] }
        return [model.selectedMidi: model.settings.thresholds.classify(cents: attempt.stats.medianSignedCents)]
    }

    private var hint: String {
        switch model.phase {
        case .idle: "Play the target or press Start, then sing"
        case .playingReference: "Listen to the target…"
        case .listening: "Sing now"
        case .finished: "Target held!"
        }
    }

    private var status: String {
        switch model.audioState {
        case .stopped: "Microphone off"
        case .permissionDenied: "Microphone access denied"
        case .noInputDevice: "No input device"
        case let .running(sampleRate, _, channel):
            "Listening: input \(channel + 1), \(Int(sampleRate)) Hz"
        case let .failed(message): "Audio error: \(message)"
        }
    }
}
