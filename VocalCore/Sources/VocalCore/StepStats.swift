import Foundation

public struct ScoredFrame: Sendable, Equatable, Codable {
    public var frame: PitchFrame
    /// `nil` when there is no target.
    public var targetMidi: Int?
    /// Error to the target; `nil` when the frame is invalid or there is no target.
    public var cents: Double?
    /// `false` while the frame must not be graded, as during the onset of a voiced segment.
    public var counted: Bool
    /// Scale practice only: whether the sung note's class is in the set.
    public var detectedInSet: Bool?
    /// Scale practice only: whether the sung note is within the range.
    public var detectedInRange: Bool?

    public init(
        frame: PitchFrame,
        targetMidi: Int?,
        cents: Double?,
        counted: Bool,
        detectedInSet: Bool? = nil,
        detectedInRange: Bool? = nil
    ) {
        self.frame = frame
        self.targetMidi = targetMidi
        self.cents = cents
        self.counted = counted
        self.detectedInSet = detectedInSet
        self.detectedInRange = detectedInRange
    }
}

/// Statistics of one attempt. Silence lowers the coverage but is never part of the error.
public struct StepStats: Sendable, Equatable, Codable {
    public var countedFrames: Int
    /// Counted, valid and measured against a target.
    public var validFrames: Int
    public var validCoverage: Double
    public var medianSignedCents: Double?
    public var medianAbsCents: Double?
    /// Share of green frames among the valid ones.
    public var inToleranceRatio: Double?
    /// Longest run of consecutive green frames.
    public var longestStableHit: TimeInterval
    /// Nearest note of the median frequency.
    public var detectedMidi: Int?
    /// Non-zero means a wrong note rather than imprecise intonation.
    public var semitoneOffset: Int?
    /// What remains of the median error once `semitoneOffset` is removed.
    public var fineCents: Double?

    public static func compute(
        _ frames: [ScoredFrame],
        thresholds: Thresholds,
        a4: Double,
        frameDuration: TimeInterval
    ) -> StepStats {
        var countedFrames = 0
        var cents: [Double] = []
        var pitches: [Double] = []
        var greenFrames = 0
        var run = 0
        var longestRun = 0
        for scored in frames where scored.counted {
            countedFrames += 1
            guard scored.frame.isValid, let error = scored.cents, let hz = scored.frame.hz else {
                run = 0
                continue
            }
            cents.append(error)
            pitches.append(hz)
            if thresholds.classify(cents: error) == .green {
                greenFrames += 1
                run += 1
                longestRun = max(longestRun, run)
            } else {
                run = 0
            }
        }

        let medianSigned = median(cents)
        let semitoneOffset = medianSigned.map { Int(($0 / 100).rounded()) }
        return StepStats(
            countedFrames: countedFrames,
            validFrames: cents.count,
            validCoverage: countedFrames == 0 ? 0 : Double(cents.count) / Double(countedFrames),
            medianSignedCents: medianSigned,
            medianAbsCents: median(cents.map { abs($0) }),
            inToleranceRatio: cents.isEmpty ? nil : Double(greenFrames) / Double(cents.count),
            longestStableHit: Double(longestRun) * frameDuration,
            detectedMidi: median(pitches).map { PitchMath.nearestMidi(toHz: $0, a4: a4) },
            semitoneOffset: semitoneOffset,
            fineCents: medianSigned.flatMap { signed in semitoneOffset.map { signed - 100 * Double($0) } }
        )
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
