import Foundation

/// What a session gathers while the exercise under it is rebuilt, for example on a new target note.
public struct SessionLog: Sendable {
    public let id = UUID()
    public private(set) var startedAt: Date?
    /// All attempts, in order.
    public private(set) var attempts: [Attempt] = []
    /// The steps that have attempts, in the order they were first tried.
    private var triedSteps: [Step] = []
    private var noteSteps: [Int: Step] = [:]

    public init() {}

    /// Returns whether the session started just now.
    @discardableResult
    public mutating func begin(at date: Date) -> Bool {
        guard startedAt == nil else { return false }
        startedAt = date
        return true
    }

    /// The same step for the same note, so that its attempts add up in the report.
    public mutating func step(forNote midi: Int) -> Step {
        let step = noteSteps[midi] ?? Step(rule: .note(midi: midi))
        noteSteps[midi] = step
        return step
    }

    /// `steps` are those of the exercise the new attempts were made at.
    public mutating func add(_ newAttempts: some Sequence<Attempt>, of steps: [Step]) {
        for attempt in newAttempts {
            attempts.append(attempt)
            if !triedSteps.contains(where: { $0.id == attempt.stepID }),
               let step = steps.first(where: { $0.id == attempt.stepID }) {
                triedSteps.append(step)
            }
        }
    }

    /// `nil` while there is no attempt. `steps` lists the whole exercise, tried or not;
    /// without it the record has the tried steps only.
    public func record(
        mode: String,
        exerciseName: String,
        steps: [Step]? = nil,
        settings: TrainerSettings,
        frameDuration: TimeInterval
    ) -> SessionRecord? {
        guard !attempts.isEmpty else { return nil }
        return SessionRecord(
            id: id,
            startedAt: startedAt ?? Date(),
            mode: mode,
            exerciseName: exerciseName,
            steps: steps ?? triedSteps,
            settings: settings,
            frameDuration: frameDuration,
            attempts: attempts
        )
    }
}
