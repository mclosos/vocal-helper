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
                targets: targets,
                detectedMidi: model.display.detectedMidi,
                resultByMidi: resultByMidi,
                onTap: model.tapKey
            )
            .frame(height: 140)

            if model.mode == .sequence {
                SequenceStripView(model: model)
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    Text(hint)
                        .font(.headline)
                    tuner
                    if let attempt = model.attempts.last {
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
        .frame(minWidth: 860, minHeight: 720)
    }

    private var tuner: some View {
        TunerView(
            cents: model.display.cents,
            accuracy: model.settings.thresholds.classify(cents: model.display.cents),
            detectedNote: model.display.noteName,
            targetNote: model.targetMidi.map { PitchMath.noteName(midi: $0) },
            hz: model.display.hz,
            level: model.display.level,
            isClipped: model.display.isClipped,
            thresholds: model.settings.thresholds
        )
    }

    private var targets: Set<Int> {
        switch model.mode {
        case .single: [model.selectedMidi]
        case .sequence: Set(model.sequence.notes)
        }
    }

    /// The latest attempt at each note.
    private var resultByMidi: [Int: Accuracy] {
        var results: [Int: Accuracy] = [:]
        for attempt in model.attempts {
            guard let step = model.steps.first(where: { $0.id == attempt.stepID }),
                  let midi = TrainerModel.note(of: step)
            else { continue }
            results[midi] = model.settings.thresholds.classify(cents: attempt.stats.medianSignedCents)
        }
        return results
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
