import Foundation

/// The raw measurements of a session: every frame of every attempt, unsmoothed,
/// including the invalid and the not counted ones.
public enum CSVExporter {
    private static let header =
        "timestamp,step_id,attempt_id,target_midi,target_hz,estimated_hz,cents,confidence,rms,valid,counted"

    public static func csv(_ record: SessionRecord) -> String {
        var lines = [header]
        for attempt in record.attempts {
            for scored in attempt.frames {
                let targetHz = scored.targetMidi.map {
                    PitchMath.hz(fromMidi: Double($0), a4: attempt.a4 ?? record.settings.a4)
                }
                lines.append([
                    number(scored.frame.timestamp),
                    attempt.stepID.uuidString,
                    attempt.id.uuidString,
                    scored.targetMidi.map { String($0) } ?? "",
                    number(targetHz),
                    number(scored.frame.hz),
                    number(scored.cents),
                    number(scored.frame.confidence),
                    number(Double(scored.frame.rms)),
                    scored.frame.isValid ? "1" : "0",
                    scored.counted ? "1" : "0",
                ].joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// A fixed locale, so that the decimal separator is a point whatever the user's region is.
    private static let locale = Locale(identifier: "en_US_POSIX")

    private static func number(_ value: Double?) -> String {
        value.map { String(format: "%.6f", locale: locale, $0) } ?? ""
    }
}
