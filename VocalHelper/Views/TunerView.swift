import SwiftUI
import VocalCore

struct TunerView: View {
    /// Smoothed, relative to the target; `nil` means no signal.
    var cents: Double?
    var accuracy: Accuracy
    var detectedNote: String?
    var targetNote: String?
    var hz: Double?
    /// Linear RMS, 0...1.
    var level: Float
    var isClipped: Bool
    var thresholds: Thresholds

    private nonisolated static let limit: Double = 100

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 32) {
                reading("Note", detectedNote ?? "—")
                reading("Target", targetNote ?? "—")
                reading("Frequency", hz.map { "\($0.formatted(.number.precision(.fractionLength(1)))) Hz" } ?? "— Hz")
            }

            scale
                .frame(height: 80)

            Text(cents.map { "\($0.signedCents) \(accuracy.symbol)" } ?? "—")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(cents == nil ? Color.gray : accuracy.color)

            HStack {
                ProgressView(value: decibelLevel) {
                    Text("Microphone level")
                }
                .frame(maxWidth: 280)
                Text("CLIP")
                    .bold()
                    .foregroundStyle(.red)
                    .opacity(isClipped ? 1 : 0)
                    .accessibilityHidden(!isClipped)
            }
        }
        .monospacedDigit()
    }

    /// -60...0 dBFS mapped to 0...1.
    private var decibelLevel: Double {
        guard level > 0 else { return 0 }
        return min(1, max(0, (20 * log10(Double(level)) + 60) / 60))
    }

    private func reading(_ title: String, _ value: String) -> some View {
        VStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title)
        }
    }

    private var scale: some View {
        Canvas { context, size in
            // Room for the labels and the pointer at both ends.
            let inset: CGFloat = 20
            let width = size.width - 2 * inset
            let baseline = size.height - 24
            func x(_ value: Double) -> CGFloat {
                inset + width * CGFloat((value + Self.limit) / (2 * Self.limit))
            }
            func zone(_ limit: Double, _ color: Color) {
                let limit = min(limit, Self.limit)
                let rect = CGRect(x: x(-limit), y: baseline - 30, width: x(limit) - x(-limit), height: 30)
                context.fill(Path(rect), with: .color(color.opacity(0.18)))
            }

            zone(thresholds.red, Accuracy.yellow.color)
            zone(thresholds.green, Accuracy.green.color)

            for value in stride(from: -Self.limit, through: Self.limit, by: 10) {
                let isLabelled = value.truncatingRemainder(dividingBy: 50) == 0
                var tick = Path()
                tick.move(to: CGPoint(x: x(value), y: baseline))
                tick.addLine(to: CGPoint(x: x(value), y: baseline - (value == 0 ? 30 : isLabelled ? 18 : 10)))
                context.stroke(tick, with: .color(.secondary), lineWidth: value == 0 ? 2 : 1)
                if isLabelled {
                    let label = Text(value > 0 ? "+\(Int(value))" : "\(Int(value))").font(.caption)
                    context.draw(label, at: CGPoint(x: x(value), y: baseline + 12))
                }
            }

            guard let cents else { return }
            let position = x(min(Self.limit, max(-Self.limit, cents)))
            var pointer = Path()
            if abs(cents) > Self.limit {
                // Off the scale: an arrow at the edge, pointing outwards.
                let direction: CGFloat = cents > 0 ? 1 : -1
                pointer.move(to: CGPoint(x: position + 14 * direction, y: baseline - 24))
                pointer.addLine(to: CGPoint(x: position - 4 * direction, y: baseline - 38))
                pointer.addLine(to: CGPoint(x: position - 4 * direction, y: baseline - 10))
                pointer.closeSubpath()
            } else {
                pointer.addRoundedRect(
                    in: CGRect(x: position - 3, y: baseline - 44, width: 6, height: 44),
                    cornerSize: CGSize(width: 3, height: 3)
                )
            }
            context.fill(pointer, with: .color(accuracy.color))
        }
        .accessibilityLabel(cents.map { "Deviation \($0.signedCents)" } ?? "No signal")
    }
}

#Preview("Samples") {
    VStack(spacing: 32) {
        ForEach([12, -35, 215, nil] as [Double?], id: \.self) { cents in
            TunerView(
                cents: cents,
                accuracy: Thresholds().classify(cents: cents),
                detectedNote: cents == nil ? nil : "A3",
                targetNote: "A3",
                hz: cents == nil ? nil : 221.5,
                level: cents == nil ? 0 : 0.2,
                isClipped: cents == 215,
                thresholds: Thresholds()
            )
        }
    }
    .frame(width: 480)
    .padding()
}
