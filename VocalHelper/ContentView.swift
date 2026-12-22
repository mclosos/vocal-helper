import SwiftUI
import VocalCore

struct ContentView: View {
    @State private var model = TrainerModel()

    var body: some View {
        VStack(spacing: 16) {
            readout
            ProgressView(value: model.display.level) {
                Text("Microphone level")
            }
            .frame(maxWidth: 280)

            Picker("Input channel", selection: $model.inputChannel) {
                ForEach(0..<model.channelCount, id: \.self) { channel in
                    Text("Input \(channel + 1)").tag(channel)
                }
            }
            .frame(maxWidth: 280)

            HStack {
                Button("Start") { model.start() }
                    .disabled(isRunning)
                Button("Stop") { model.stop() }
                    .disabled(!isRunning)
            }

            Text(status)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(minWidth: 480, minHeight: 360)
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
