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
        func stats(_ frames: [ScoredFrame], a4: Double) -> StepStats {
            StepStats.compute(frames, thresholds: thresholds, a4: a4, frameDuration: frameDuration)
        }
        // Medians and ratios are taken over the pooled frames, not averaged over attempts.
        func aggregate(_ attempts: [Attempt]) -> AggregateStats {
            // The tuning only names the detected note, which an aggregate does not have.
            let pooled = stats(attempts.flatMap(\.frames), a4: a4)
            return AggregateStats(
                attemptCount: attempts.count,
                medianSignedCents: pooled.medianSignedCents,
                medianAbsCents: pooled.medianAbsCents,
                inToleranceRatio: pooled.inToleranceRatio,
                validCoverage: pooled.validCoverage,
                // A hit cannot continue from one attempt into the next.
                totalStableHit: attempts.reduce(0) { $0 + stats($1.frames, a4: a4).longestStableHit }
            )
        }

        self.steps = steps.map { step in
            let own = attempts.filter { $0.stepID == step.id }
            return StepReport(
                step: step,
                latest: own.last,
                latestStats: own.last.map { stats($0.frames, a4: $0.a4 ?? a4) },
                attemptCount: own.count
            )
        }
        latestAttempts = aggregate(self.steps.compactMap(\.latest))
        allAttempts = aggregate(attempts)

        let isScale = steps.contains { if case .scale = $0.rule { true } else { false } }
        guard isScale else { return }
        let voiced = attempts.flatMap(\.frames).filter { $0.counted && $0.frame.isValid && $0.cents != nil }
        let notes = Dictionary(grouping: voiced.filter { $0.targetMidi != nil }) { $0.targetMidi ?? 0 }
        func share(_ isOutside: (ScoredFrame) -> Bool) -> Double? {
            voiced.isEmpty ? nil : Double(voiced.count(where: isOutside)) / Double(voiced.count)
        }
        scale = ScaleBreakdown(
            notes: notes.sorted { $0.key < $1.key }.map { midi, frames in
                let note = stats(frames, a4: a4)
                return NoteReport(
                    midi: midi,
                    duration: Double(note.validFrames) * frameDuration,
                    medianSignedCents: note.medianSignedCents,
                    medianAbsCents: note.medianAbsCents,
                    inToleranceRatio: note.inToleranceRatio
                )
            },
            outOfSetRatio: share { $0.detectedInSet == false },
            outOfRangeRatio: share { $0.detectedInRange == false }
        )
    }
}
