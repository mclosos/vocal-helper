import AppKit
import SwiftUI
import VocalCore

struct ContentView: View {
    @State private var model = TrainerModel()

    var body: some View {
        VStack(spacing: 12) {
            AudioStatusView(
                state: model.audioState,
                hasChosenDevice: model.settings.inputDevice != nil,
                retry: model.retryAudio
            )
            if let message = model.warning {
                HStack {
                    Label(message, systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("Dismiss") { model.warning = nil }
                }
                .padding(8)
                .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            }

            PianoView(
                lowMidi: model.settings.keyboardLowMidi,
                highMidi: model.settings.keyboardHighMidi,
                targets: targets,
                allowed: model.mode == .scale ? Set(model.scale.allowedMidis) : nil,
                detectedMidi: model.display.detectedMidi,
                resultByMidi: resultByMidi,
                onTap: model.tapKey
            )
            .frame(height: 140)

            switch model.mode {
            case .single: EmptyView()
            case .sequence: SequenceStripView(model: model)
            case .scale: ScalePanel(model: model)
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    Text(hint)
                        .font(.headline)
                    tuner
                    if model.mode == .scale {
                        Text(membership)
                            .font(.title3)
                    }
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
        .onDisappear { model.shutDown() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.shutDown()
        }
        .sheet(item: $model.report) { session in
            ReportView(
                session: session,
                thresholds: model.settings.thresholds,
                canRetry: model.canRetry(session),
                retry: { model.retry(session, step: $0) }
            )
        }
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
        case .scale: []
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

    /// Whether the sung note belongs to the set and the range.
    private var membership: String {
        guard let midi = model.display.detectedMidi else { return " " }
        let name = PitchMath.noteName(midi: midi)
        let inSet = model.scale.pitchClasses.contains(PitchMath.pitchClass(midi: midi))
        if !model.scale.isInRange(midi: midi) {
            return inSet ? "\(name): out of range" : "\(name): out of set, out of range"
        }
        return inSet ? "\(name): in set" : "\(name): out of set"
    }

    private var hint: String {
        switch model.phase {
        case .idle:
            model.mode == .scale ? "Press Start, then sing" : "Play the target or press Start, then sing"
        case .playingReference: "Listen to the target…"
        case .listening: model.mode == .scale ? "Sing any allowed note" : "Sing now"
        case .finished: "Target held!"
        }
    }

    private var status: String {
        switch model.audioState {
        case .stopped: "Microphone off"
        case .permissionDenied: "Microphone access denied"
        case .noInputDevice: "No input device"
        case .deviceDisconnected: "Input device disconnected"
        // The device is named, so that a move to another microphone cannot go unnoticed.
        case let .running(sampleRate, _, channel, device):
            "Listening: \(device), input \(channel + 1), \(Int(sampleRate)) Hz"
        case let .failed(message): "Audio error: \(message)"
        }
    }
}
