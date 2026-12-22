import SwiftUI
import VocalCore

struct ContentView: View {
    @State private var model = TrainerModel()

    var body: some View {
        VStack(spacing: 16) {
            AudioStatusView(state: model.audioState, retry: model.start)
            readout
            ProgressView(value: model.display.level) {
                Text("Microphone level")
            }
            .frame(maxWidth: 280)

            channelPicker

            HStack {
                Button("Start") { model.start() }
                    .disabled(isRunning)
                Button("Stop") { model.stop() }
                    .disabled(model.audioState == .stopped)
            }

            Text(status)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(minWidth: 480, minHeight: 360)
    }

    private var channelPicker: some View {
        VStack(spacing: 4) {
            Picker("Input channel", selection: $model.settings.inputChannel) {
                // The selection stays listed even if the current device has fewer channels.
                ForEach(0..<max(model.channelCount, model.settings.inputChannel + 1), id: \.self) { channel in
                    Text("Input \(channel + 1)").tag(channel)
                }
            }
            .frame(maxWidth: 280)

            if let channel = model.unavailableChannel {
                Text("Input \(channel + 1) is not available on this device, using Input 1.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var readout: some View {
        VStack(spacing: 4) {
            Text(model.display.noteName ?? "—")
                .font(.system(size: 72, weight: .bold))
            Text(model.display.hz.map { "\($0.formatted(.number.precision(.fractionLength(1)))) Hz" } ?? "— Hz")
                .font(.title2)
            Text(cents)
                .font(.title)
        }
        .monospacedDigit()
    }

    private var cents: String {
        guard let cents = model.display.centsToNearest else { return "— ¢" }
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(0))
            .sign(strategy: .always(includingZero: false))
        return "\(cents.formatted(style)) ¢"
    }

    private var isRunning: Bool {
        if case .running = model.audioState { true } else { false }
    }

    private var status: String {
        switch model.audioState {
        case .stopped: "Stopped"
        case .permissionDenied: "Microphone access denied"
        case .noInputDevice: "No input device"
        case let .running(sampleRate, _, channel):
            "Listening: input \(channel + 1), \(Int(sampleRate)) Hz"
        case let .failed(message): "Audio error: \(message)"
        }
    }
}
