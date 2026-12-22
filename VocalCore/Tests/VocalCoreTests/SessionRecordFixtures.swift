import Foundation
@testable import VocalCore

extension Synthetic {
    /// A one-step session. `cents` has one entry per frame, `nil` for no signal.
    static func record(cents: [Double?]) -> SessionRecord {
        let step = Step(rule: .note(midi: target))
        let frames = cents.map { scored(cents: $0) }
        let attempt = Attempt(
            id: UUID(),
            stepID: step.id,
            frames: frames,
            stats: StepStats.compute(frames, thresholds: Thresholds(), a4: 440, frameDuration: frameDuration),
            end: .manual
        )
        return SessionRecord(
            id: UUID(),
            // Whole seconds: ISO 8601 encoding drops fractions.
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            mode: "single",
            exerciseName: "Single note",
            steps: [step],
            settings: TrainerSettings(),
            frameDuration: frameDuration,
            attempts: [attempt]
        )
    }
}
