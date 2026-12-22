import Foundation

/// One practice session as it is stored. The exercise and settings are kept with the results,
/// so that progress can be compared between equal conditions.
public struct SessionRecord: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    /// "single", "sequence" or "scale".
    public var mode: String
    public var exerciseName: String
    public var steps: [Step]
    /// Snapshot: thresholds, A4, gate and success parameters.
    public var settings: TrainerSettings
    public var frameDuration: TimeInterval
    public var attempts: [Attempt]
    /// The raw recording next to the session file, if one was made. Audio restarts add
    /// further parts with the suffixes "-2", "-3" and so on.
    public var audioFileName: String?

    public init(
        id: UUID,
        startedAt: Date,
        mode: String,
        exerciseName: String,
        steps: [Step],
        settings: TrainerSettings,
        frameDuration: TimeInterval,
        attempts: [Attempt]
    ) {
        self.id = id
        self.startedAt = startedAt
        self.mode = mode
        self.exerciseName = exerciseName
        self.steps = steps
        self.settings = settings
        self.frameDuration = frameDuration
        self.attempts = attempts
    }

    /// Every tuning used by the attempts, lowest first.
    public var tunings: [Double] {
        Set(attempts.map { $0.a4 ?? settings.a4 }).sorted()
    }

    /// Graded with the given thresholds, which may differ from the stored ones.
    public func report(thresholds: Thresholds) -> SessionReport {
        SessionReport(
            steps: steps, attempts: attempts, thresholds: thresholds, a4: settings.a4,
            frameDuration: frameDuration
        )
    }
}
