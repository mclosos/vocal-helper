import SwiftUI
import VocalCore

/// The allowed notes of the scale mode: presets, tonic and type or a custom set, and the range.
struct ScalePanel: View {
    var model: TrainerModel

    var body: some View {
        let scale = model.scale
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(scale.name)
                    .font(.headline)
                Spacer()
                Menu("Presets") {
                    ForEach(ScaleSet.presets) { preset in
                        Button(preset.name) { model.load(preset) }
                    }
                    if let saved = model.userScales, !saved.isEmpty {
                        Divider()
                        ForEach(saved) { scale in
                            Button(scale.name) { model.load(scale) }
                        }
                        Menu("Delete") {
                            ForEach(saved) { scale in
                                Button(scale.name) { model.deleteScale(scale.id) }
                            }
                        }
                    }
                    Divider()
                    Button("Custom") { model.editScale { $0.name = "Custom" } }
                }
                .fixedSize()
                Menu("Tonic and type") {
                    ForEach(0..<12, id: \.self) { tonic in
                        Menu(Self.className(tonic)) {
                            ForEach(ScaleType.allCases, id: \.self) { type in
                                Button(Self.title(of: type)) { apply(tonic: tonic, type: type) }
                            }
                        }
                    }
                }
                .fixedSize()
            }

            HStack(spacing: 4) {
                ForEach(0..<12, id: \.self) { pitchClass in
                    Toggle(Self.className(pitchClass), isOn: isAllowed(pitchClass))
                        .toggleStyle(.button)
                }
                Spacer()
                Stepper(value: lowMidi, in: 36...scale.highMidi) {
                    Text("From \(PitchMath.noteName(midi: scale.lowMidi))")
                }
                Stepper(value: highMidi, in: scale.lowMidi...83) {
                    Text("to \(PitchMath.noteName(midi: scale.highMidi))")
                }
            }

            Text(allowedNotes)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var allowedNotes: String {
        let names = model.scale.allowedMidis.map { PitchMath.noteName(midi: $0) }
        return names.isEmpty ? "No allowed notes" : "Allowed: " + names.joined(separator: " ")
    }

    /// A class name is a note name without its octave.
    private static func className(_ pitchClass: Int) -> String {
        String(PitchMath.noteName(midi: 60 + pitchClass).dropLast())
    }

    private static func title(of type: ScaleType) -> String {
        switch type {
        case .major: "major"
        case .naturalMinor: "natural minor"
        case .majorPentatonic: "major pentatonic"
        case .minorPentatonic: "minor pentatonic"
        case .chromatic: "chromatic (range only)"
        }
    }

    private func apply(tonic: Int, type: ScaleType) {
        let name = type == .chromatic ? "Range only" : "\(Self.className(tonic)) \(Self.title(of: type))"
        model.editScale {
            $0.name = name
            $0.pitchClasses = ScaleSet(
                name: name, tonic: tonic, type: type, lowMidi: $0.lowMidi, highMidi: $0.highMidi
            ).pitchClasses
        }
    }

    private func isAllowed(_ pitchClass: Int) -> Binding<Bool> {
        Binding(
            get: { model.scale.pitchClasses.contains(pitchClass) },
            set: { isOn in
                model.editScale {
                    $0.name = "Custom"
                    if isOn {
                        $0.pitchClasses.insert(pitchClass)
                    } else {
                        $0.pitchClasses.remove(pitchClass)
                    }
                }
            }
        )
    }

    private var lowMidi: Binding<Int> {
        Binding(get: { model.scale.lowMidi }, set: { value in model.editScale { $0.lowMidi = value } })
    }

    private var highMidi: Binding<Int> {
        Binding(get: { model.scale.highMidi }, set: { value in model.editScale { $0.highMidi = value } })
    }
}
