import SwiftUI
import VocalCore

struct ControlsPanel: View {
    @Bindable var model: TrainerModel

    var body: some View {
        Form {
            Section("Exercise") {
                LabeledContent("Mode", value: "Single note")
                HStack {
                    Button("Play target") { model.playTarget() }
                        .keyboardShortcut(.space, modifiers: [])
                    Button("Repeat") { model.repeatStep() }
                        .keyboardShortcut("r", modifiers: [])
                }
                HStack {
                    Button("Start") { model.startListening() }
                        .disabled(model.phase == .listening)
                    Button("Stop") { model.stop() }
                        .keyboardShortcut(.escape, modifiers: [])
                        .disabled(model.audioState == .stopped && model.phase == .idle)
                }
                LabeledContent("Target") {
                    HStack(spacing: 4) {
                        shiftButton("−8ve", semitones: -12, key: .downArrow)
                        shiftButton("−1", semitones: -1, key: .leftArrow)
                        shiftButton("+1", semitones: 1, key: .rightArrow)
                        shiftButton("+8ve", semitones: 12, key: .upArrow)
                    }
                }
            }

            Section("Accuracy") {
                Stepper(value: greenThreshold, in: 5...100, step: 5) {
                    Text("Green ≤ \(Int(model.settings.thresholds.green)) ¢")
                }
                Stepper(value: redThreshold, in: 5...200, step: 5) {
                    Text("Red > \(Int(model.settings.thresholds.red)) ¢")
                }
                Stepper(value: $model.settings.a4, in: 400...480, step: 1) {
                    Text("A4 = \(Int(model.settings.a4)) Hz")
                }
            }

            Section("Audio") {
                Picker("Input channel", selection: $model.settings.inputChannel) {
                    // The selection stays listed even if the current device has fewer channels.
                    ForEach(0..<max(model.channelCount, model.settings.inputChannel + 1), id: \.self) { channel in
                        Text("Input \(channel + 1)").tag(channel)
                    }
                }
                if let channel = model.unavailableChannel {
                    Text("Input \(channel + 1) is not available on this device, using Input 1.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Slider(value: $model.settings.referenceVolume, in: 0...1) {
                    Text("Reference volume")
                }
            }

            Section("Keyboard") {
                // The detector covers C2 to B5.
                Stepper(value: $model.settings.keyboardLowMidi, in: 36...(model.settings.keyboardHighMidi - 12)) {
                    Text("Lowest key: \(PitchMath.noteName(midi: model.settings.keyboardLowMidi))")
                }
                Stepper(value: $model.settings.keyboardHighMidi, in: (model.settings.keyboardLowMidi + 12)...83) {
                    Text("Highest key: \(PitchMath.noteName(midi: model.settings.keyboardHighMidi))")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shiftButton(_ title: String, semitones: Int, key: KeyEquivalent) -> some View {
        Button(title) { model.shiftTarget(by: semitones) }
            .keyboardShortcut(key, modifiers: [])
    }

    private var greenThreshold: Binding<Double> {
        Binding(get: { model.settings.thresholds.green }, set: { model.settings.thresholds.setGreen($0) })
    }

    private var redThreshold: Binding<Double> {
        Binding(get: { model.settings.thresholds.red }, set: { model.settings.thresholds.setRed($0) })
    }
}
