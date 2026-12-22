import SwiftUI
import VocalCore

/// The steps of the sequence with the latest result of each.
struct SequenceStripView: View {
    var model: TrainerModel
    @State private var isRenaming = false
    @State private var newName = ""

    private static let dragPrefix = "step:"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.sequence.name)
                    .font(.headline)
                Spacer()
                Menu("Sequences") {
                    ForEach(NoteSequence.presets) { preset in
                        Button(preset.name) { model.load(preset) }
                    }
                    if let saved = model.userSequences, !saved.isEmpty {
                        Divider()
                        ForEach(saved) { sequence in
                            Button(sequence.name) { model.load(sequence) }
                        }
                        Menu("Delete") {
                            ForEach(saved) { sequence in
                                Button(sequence.name) { model.deleteSequence(sequence.id) }
                            }
                        }
                    }
                }
                .fixedSize()
                Button("Rename…") {
                    newName = model.sequence.name
                    isRenaming = true
                }
                Button("New sequence") { model.newSequence() }
                Button("Play sequence") { model.playSequence() }
                    .disabled(model.sequence.notes.isEmpty)
            }
            .disabled(!model.canEditSequence)

            if model.steps.isEmpty {
                Text("Click piano keys to add notes")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 68)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(model.steps.enumerated()), id: \.element.id) { index, step in
                            card(index: index, step: step)
                        }
                    }
                    .padding(2)
                }
                .frame(minHeight: 68)
            }
        }
        // An alert, so that typing a name does not trigger the single-key shortcuts.
        .alert("Rename sequence", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { model.renameSequence(to: newName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func card(index: Int, step: Step) -> some View {
        let attempt = model.attempts.latest(for: step.id)
        let cents = attempt?.stats.medianSignedCents
        let accuracy = model.settings.thresholds.classify(cents: cents)
        let isCurrent = index == model.currentIndex

        return Button {
            model.selectStep(index)
        } label: {
            VStack(spacing: 2) {
                Text("\(index + 1)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(TrainerModel.note(of: step).map { PitchMath.noteName(midi: $0) } ?? "")
                    .font(.title2.bold())
                // Blank until the step has been tried; "—" means there was no signal.
                Text(attempt == nil ? " " : cents.map { "\($0.signedCents) \(accuracy.symbol)" } ?? "—")
                    .font(.caption)
            }
            .monospacedDigit()
            .frame(width: 76, height: 64)
            .background(attempt == nil ? Color.gray.opacity(0.1) : accuracy.color.opacity(0.3))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isCurrent ? Color.accentColor : .clear, lineWidth: 3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .contextMenu {
            Button("Remove") { model.removeNote(at: index) }
                .disabled(!model.canEditSequence)
        }
        .draggable("\(Self.dragPrefix)\(index)")
        .dropDestination(for: String.self) { items, _ in
            guard let item = items.first, item.hasPrefix(Self.dragPrefix),
                  let source = Int(item.dropFirst(Self.dragPrefix.count))
            else { return false }
            model.moveNote(from: source, to: index)
            return true
        }
    }
}
