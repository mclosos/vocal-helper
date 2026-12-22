import Foundation

/// What a step asks the singer to hit.
public enum TargetRule: Sendable, Equatable, Codable {
    /// M1/M2: the exact note, octave included.
    case note(midi: Int)
    /// M3: the nearest allowed note of the set.
    case scale(ScaleSet)

    /// Scale practice has no goal to reach, so it runs until it is stopped.
    var isContinuous: Bool {
        if case .scale = self { true } else { false }
    }

    /// The note a sung frequency is measured against.
    func target(for hz: Double, a4: Double) -> Int? {
        switch self {
        case let .note(midi): midi
        case let .scale(scale): scale.nearestAllowedMidi(toHz: hz, a4: a4)
        }
    }
}

public struct EvaluatorConfig: Sendable, Equatable, Codable {
    public var onsetIgnore: TimeInterval = 0.1
    /// Silence this long ends a voiced segment.
    public var voiceGap: TimeInterval = 0.15
    public var successWindow: TimeInterval = 0.4
    public var successMinValid: TimeInterval = 0.3
    public var successGreenRatio = 0.8
    /// Hop size / sample rate.
    public var frameDuration: TimeInterval

    public init(settings: TrainerSettings, frameDuration: TimeInterval) {
        onsetIgnore = settings.onsetIgnore
        successWindow = settings.successWindow
        successMinValid = settings.successMinValid
        successGreenRatio = settings.successGreenRatio
        self.frameDuration = frameDuration
    }
}

/// Grades the frames of one attempt.
public struct StepEvaluator: Sendable {
    private let rule: TargetRule
    private let thresholds: Thresholds
    let a4: Double
    private let config: EvaluatorConfig
    /// While set, nothing is counted until the evaluator has heard a pause.
    private var awaitsPause: Bool
    private var silenceStart: TimeInterval?
    private var onset: TimeInterval?
    private var lastValid: TimeInterval?

    var frameDuration: TimeInterval { config.frameDuration }

    public private(set) var frames: [ScoredFrame] = []
    /// Stays `true` once the success criterion has been met.
    public private(set) var isSuccess = false

    /// `requireFreshOnset` keeps a note that is still being held from counting for this step too.
    public init(
        rule: TargetRule,
        thresholds: Thresholds,
        a4: Double,
        config: EvaluatorConfig,
        requireFreshOnset: Bool = false
    ) {
        awaitsPause = requireFreshOnset
        self.rule = rule
        self.thresholds = thresholds
        self.a4 = a4
        self.config = config
    }

    @discardableResult
    public mutating func add(_ frame: PitchFrame) -> ScoredFrame {
        var target: Int?
        var cents: Double?
        var detectedInSet: Bool?
        var detectedInRange: Bool?
        if awaitsPause {
            listenForPause(frame)
        }
        if frame.isValid, let hz = frame.hz {
            // A new segment starts after enough silence. Onsets are transitions, not wrong notes.
            if !awaitsPause, lastValid.map({ frame.timestamp - $0 - config.frameDuration >= config.voiceGap }) ?? true {
                onset = frame.timestamp
            }
            if !awaitsPause {
                lastValid = frame.timestamp
            }
            target = rule.target(for: hz, a4: a4)
            cents = target.map {
                PitchMath.cents(hz, relativeTo: PitchMath.hz(fromMidi: Double($0), a4: a4))
            }
            if case let .scale(scale) = rule {
                let sung = PitchMath.nearestMidi(toHz: hz, a4: a4)
                detectedInSet = scale.pitchClasses.contains(PitchMath.pitchClass(midi: sung))
                detectedInRange = scale.isInRange(midi: sung)
            }
        } else if case let .note(midi) = rule {
            target = midi
        }

        let inOnset = onset.map { frame.timestamp < $0 + config.onsetIgnore } ?? false
        let scored = ScoredFrame(
            frame: frame,
            targetMidi: target,
            cents: cents,
            counted: !inOnset && !awaitsPause,
            detectedInSet: detectedInSet,
            detectedInRange: detectedInRange
        )
        frames.append(scored)
        isSuccess = isSuccess || meetsCriterion(at: frame.timestamp)
        return scored
    }

    public func stats() -> StepStats {
        StepStats.compute(frames, thresholds: thresholds, a4: a4, frameDuration: config.frameDuration)
    }

    private mutating func listenForPause(_ frame: PitchFrame) {
        guard !frame.isValid else {
            silenceStart = nil
            return
        }
        let start = silenceStart ?? frame.timestamp
        silenceStart = start
        if frame.timestamp - start + config.frameDuration >= config.voiceGap {
            awaitsPause = false
        }
    }

    private func meetsCriterion(at now: TimeInterval) -> Bool {
        var valid = 0
        var green = 0
        for scored in frames.reversed() {
            guard scored.frame.timestamp > now - config.successWindow else { break }
            guard scored.counted, let cents = scored.cents else { continue }
            valid += 1
            if thresholds.classify(cents: cents) == .green {
                green += 1
            }
        }
        return valid > 0
            && Double(valid) * config.frameDuration >= config.successMinValid
            && Double(green) / Double(valid) >= config.successGreenRatio
    }
}
