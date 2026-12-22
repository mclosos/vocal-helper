import SwiftUI
import VocalCore

/// The result of an attempt. Graded from the stored cents, so new thresholds apply at once.
struct AttemptSummary: View {
    let attempt: Attempt
    let thresholds: Thresholds

    var body: some View {
        let accuracy = thresholds.classify(cents: attempt.stats.medianSignedCents)
        HStack {
            Text(accuracy.symbol)
                .bold()
                .foregroundStyle(accuracy.color)
            Text("\(ending): \(result)")
        }
        .font(.title3)
        .monospacedDigit()
    }

    private var ending: String {
        switch attempt.end {
        case .success: "Target held"
        case .manual: "Stopped"
        case .timeout: "Timed out"
        }
    }

    /// A wrong note (semitones) is reported apart from imprecise intonation (cents).
    private var result: String {
        let stats = attempt.stats
        guard let median = stats.medianSignedCents, let semitones = stats.semitoneOffset,
              let fine = stats.fineCents
        else { return "no signal" }
        guard semitones != 0 else { return "median \(median.signedCents)" }
        let count = semitones.formatted(.number.sign(strategy: .always()))
        let unit = abs(semitones) == 1 ? "semitone" : "semitones"
        return "median \(median.signedCents) (\(count) \(unit), \(fine.signedCents))"
    }
}
