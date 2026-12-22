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

/// Statistics of a session. Everything is recomputed from the frames, so current thresholds apply.
public struct SessionReport: Sendable, Equatable {
    public var steps: [StepReport]
    /// One attempt per step, the latest one.
    public var latestAttempts: AggregateStats
    public var allAttempts: AggregateStats

    public init(
        steps: [Step],
        attempts: [Attempt],
        thresholds: Thresholds,
        a4: Double,
        frameDuration: TimeInterval
    ) {
        func stats(_ frames: [ScoredFrame]) -> StepStats {
            StepStats.compute(frames, thresholds: thresholds, a4: a4, frameDuration: frameDuration)
        }
        // Medians and ratios are taken over the pooled frames, not averaged over attempts.
        func aggregate(_ attempts: [Attempt]) -> AggregateStats {
            let pooled = stats(attempts.flatMap(\.frames))
            return AggregateStats(
                attemptCount: attempts.count,
                medianSignedCents: pooled.medianSignedCents,
                medianAbsCents: pooled.medianAbsCents,
                inToleranceRatio: pooled.inToleranceRatio,
                validCoverage: pooled.validCoverage,
                // A hit cannot continue from one attempt into the next.
                totalStableHit: attempts.reduce(0) { $0 + stats($1.frames).longestStableHit }
            )
        }

        self.steps = steps.map { step in
            let own = attempts.filter { $0.stepID == step.id }
            return StepReport(
                step: step,
                latest: own.last,
                latestStats: own.last.map { stats($0.frames) },
                attemptCount: own.count
            )
        }
        latestAttempts = aggregate(self.steps.compactMap(\.latest))
        allAttempts = aggregate(attempts)
    }
}
