import Foundation
import VocalCore

/// What a report is built from.
struct SessionSnapshot: Identifiable {
    var id = UUID()
    var mode: TrainerMode
    var exerciseName: String
    var steps: [Step]
    var attempts: [Attempt]
    var frameDuration: TimeInterval
    var a4: Double

    func report(thresholds: Thresholds) -> SessionReport {
        SessionReport(
            steps: steps, attempts: attempts, thresholds: thresholds, a4: a4, frameDuration: frameDuration
        )
    }
}
