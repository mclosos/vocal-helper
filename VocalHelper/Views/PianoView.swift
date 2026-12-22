import SwiftUI
import VocalCore

struct PianoView: View {
    var lowMidi: Int
    var highMidi: Int
    /// Selected target notes.
    var targets: Set<Int>
    /// Notes allowed by the exercise, others are dimmed; `nil` means all.
    var allowed: Set<Int>? = nil
    var detectedMidi: Int?
    /// Last result per target.
    var resultByMidi: [Int: Accuracy]
    var onTap: (Int) -> Void

    private static let blackPitchClasses: Set<Int> = [1, 3, 6, 8, 10]

    private static func isBlack(_ midi: Int) -> Bool {
        blackPitchClasses.contains(PitchMath.pitchClass(midi: midi))
    }

    /// Widened to white keys at both ends, so that a black key always has two neighbours.
    private var keys: [Int] {
        let low = Self.isBlack(lowMidi) ? lowMidi - 1 : lowMidi
        let high = Self.isBlack(highMidi) ? highMidi + 1 : highMidi
        return Array(low...max(low, high))
    }

    var body: some View {
        GeometryReader { geometry in
            let whites = keys.filter { !Self.isBlack($0) }
            let width = geometry.size.width / CGFloat(whites.count)
            let blackWidth = width * 0.65

            ZStack(alignment: .topLeading) {
                ForEach(Array(whites.enumerated()), id: \.element) { index, midi in
                    key(midi)
                        .frame(width: width, height: geometry.size.height)
                        .offset(x: CGFloat(index) * width)
                }
                ForEach(keys.filter(Self.isBlack), id: \.self) { midi in
                    // Centered on the border after the white key below it.
                    let border = CGFloat(whites.filter { $0 < midi }.count) * width
                    key(midi)
                        .frame(width: blackWidth, height: geometry.size.height * 0.62)
                        .offset(x: border - blackWidth / 2)
                }
            }
        }
    }

    private func key(_ midi: Int) -> some View {
        let isBlack = Self.isBlack(midi)
        let isTarget = targets.contains(midi)
        let isDetected = detectedMidi == midi
        let name = PitchMath.noteName(midi: midi)

        return Button {
            onTap(midi)
        } label: {
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(isDetected ? Color.accentColor : isBlack ? .black : .white)
                Rectangle()
                    .strokeBorder(isTarget ? Color.blue : .gray, lineWidth: isTarget ? 4 : 0.5)
                VStack(spacing: 4) {
                    if isDetected {
                        Text("●")
                    }
                    if let result = resultByMidi[midi] {
                        Text(result.symbol)
                            .bold()
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 18)
                            .background(result.color, in: Circle())
                    }
                    Text(name)
                        .font(.system(size: isBlack ? 8 : 11))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .padding(.bottom, 4)
                .foregroundStyle(isBlack || isDetected ? .white : .black)
            }
        }
        .buttonStyle(.plain)
        .opacity(allowed.map { $0.contains(midi) ? 1 : 0.35 } ?? 1)
        .help(name)
        .accessibilityLabel(isTarget ? "\(name), target" : name)
    }
}

#Preview("B2–E4") {
    PianoView(lowMidi: 47, highMidi: 64, targets: [57], detectedMidi: 59, resultByMidi: [57: .yellow]) { _ in }
        .frame(width: 640, height: 140)
        .padding()
}

#Preview("C2–C5") {
    PianoView(lowMidi: 36, highMidi: 72, targets: [61], detectedMidi: 61, resultByMidi: [61: .green]) { _ in }
        .frame(width: 800, height: 140)
        .padding()
}
