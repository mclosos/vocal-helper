import Foundation

public struct StepReport: Sendable, Equatable {
    public var step: Step
    public var latest: Attempt?
    /// Of the latest attempt, with the report's thresholds.
    public var latestStats: StepStats?
    public var attemptCount: Int
}

public struct AggregateStats: Sendable, Equatable {
    public var attemptCount: Int
    public var medianSignedCents: Double?
    public var medianAbsCents: Double?
    public var inToleranceRatio: Double?
    public var validCoverage: Double
    public var totalStableHit: TimeInterval
}

/// How one allowed note went during scale practice.
public struct NoteReport: Sendable, Equatable, Identifiable {
    /// The target note.
    public var midi: Int
    /// Time sung nearest to this note.
    public var duration: TimeInterval
    public var medianSignedCents: Double?
    public var medianAbsCents: Double?
    public var inToleranceRatio: Double?
    public var id: Int { midi }
}

/// Scale practice over all attempts, broken down by target note.
public struct ScaleBreakdown: Sendable, Equatable {
    /// Only the notes that were sung to, lowest first.
    public var notes: [NoteReport]
    /// Shares of the graded voice time; `nil` without any.
    public var outOfSetRatio: Double?
    public var outOfRangeRatio: Double?
}

/// Statistics of a session. Everything is recomputed from the frames, so current thresholds apply.
public struct SessionReport: Sendable, Equatable {
    public var steps: [StepReport]
    /// One attempt per step, the latest one.
    public var latestAttempts: AggregateStats
    public var allAttempts: AggregateStats
    /// Only for scale practice.
    public var scale: ScaleBreakdown?

    public init(
        steps: [Step],
        attempts: [Attempt],
        thresholds: Thresholds,
        a4: Double,
        frameDuration: TimeInterval
    ) {
        // Every attempt is timed with its own frame duration: the sample rate can change during a session.
        func duration(of attempt: Attempt) -> TimeInterval {
            attempt.frameDuration ?? frameDuration
        }
        func stats(_ attempt: Attempt) -> StepStats {
            StepStats.compute(
                attempt.frames, thresholds: thresholds, a4: attempt.a4 ?? a4, frameDuration: duration(of: attempt)
            )
        }
        // Medians are taken over the pooled frames, not averaged over attempts; ratios are shares of time.
        func aggregate(_ attempts: [Attempt]) -> AggregateStats {
            // The tuning and frame duration passed here do not affect the medians.
            let pooled = StepStats.compute(
                attempts.flatMap(\.frames), thresholds: thresholds, a4: a4, frameDuration: frameDuration
            )
            var counted: TimeInterval = 0
            var valid: TimeInterval = 0
            var inTolerance: TimeInterval = 0
            var stableHit: TimeInterval = 0
            for attempt in attempts {
                let own = stats(attempt)
                let ownValid = Double(own.validFrames) * duration(of: attempt)
                counted += Double(own.countedFrames) * duration(of: attempt)
                valid += ownValid
                inTolerance += (own.inToleranceRatio ?? 0) * ownValid
                // A hit cannot continue from one attempt into the next.
                stableHit += own.longestStableHit
            }
            return AggregateStats(
                attemptCount: attempts.count,
                medianSignedCents: pooled.medianSignedCents,
                medianAbsCents: pooled.medianAbsCents,
                inToleranceRatio: valid > 0 ? inTolerance / valid : nil,
                validCoverage: counted > 0 ? valid / counted : 0,
                totalStableHit: stableHit
            )
        }

        self.steps = steps.map { step in
            let own = attempts.filter { $0.stepID == step.id }
            return StepReport(
                step: step,
                latest: own.last,
                latestStats: own.last.map(stats),
                attemptCount: own.count
            )
        }
        latestAttempts = aggregate(self.steps.compactMap(\.latest))
        allAttempts = aggregate(attempts)

        let isScale = steps.contains { if case .scale = $0.rule { true } else { false } }
        guard isScale else { return }
        // Graded voice frames, each with the time it stands for.
        let voiced = attempts.flatMap { attempt in
            attempt.frames
                .filter { $0.counted && $0.frame.isValid && $0.cents != nil }
                .map { (frame: $0, duration: duration(of: attempt)) }
        }
        let total = voiced.reduce(0) { $0 + $1.duration }
        func time(_ frames: [(frame: ScoredFrame, duration: TimeInterval)], where matches: (ScoredFrame) -> Bool)
            -> TimeInterval {
            frames.reduce(0) { matches($1.frame) ? $0 + $1.duration : $0 }
        }
        let notes = Dictionary(grouping: voiced.filter { $0.frame.targetMidi != nil }) { $0.frame.targetMidi ?? 0 }
        scale = ScaleBreakdown(
            notes: notes.sorted { $0.key < $1.key }.map { midi, sung in
                let medians = StepStats.compute(
                    sung.map(\.frame), thresholds: thresholds, a4: a4, frameDuration: frameDuration
                )
                let noteTime = sung.reduce(0) { $0 + $1.duration }
                let green = time(sung) { thresholds.classify(cents: $0.cents) == .green }
                return NoteReport(
                    midi: midi,
                    duration: noteTime,
                    medianSignedCents: medians.medianSignedCents,
                    medianAbsCents: medians.medianAbsCents,
                    inToleranceRatio: noteTime > 0 ? green / noteTime : nil
                )
            },
            outOfSetRatio: total > 0 ? time(voiced) { $0.detectedInSet == false } / total : nil,
            outOfRangeRatio: total > 0 ? time(voiced) { $0.detectedInRange == false } / total : nil
        )
    }
}
