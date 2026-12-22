import Foundation

/// What a step asks the singer to hit.
public enum TargetRule: Sendable, Equatable, Codable {
    /// M1/M2: the exact note, octave included.
    case note(midi: Int)

    /// The note a sung frequency is measured against.
    func target(for hz: Double, a4: Double) -> Int? {
        switch self {
        case let .note(midi): midi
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
    private let a4: Double
    private let config: EvaluatorConfig
    private var onset: TimeInterval?
    private var lastValid: TimeInterval?

    public private(set) var frames: [ScoredFrame] = []
    /// Stays `true` once the success criterion has been met.
    public private(set) var isSuccess = false

    public init(rule: TargetRule, thresholds: Thresholds, a4: Double, config: EvaluatorConfig) {
        self.rule = rule
        self.thresholds = thresholds
        self.a4 = a4
        self.config = config
    }

    @discardableResult
    public mutating func add(_ frame: PitchFrame) -> ScoredFrame {
        var target: Int?
        var cents: Double?
        if frame.isValid, let hz = frame.hz {
            // A new segment starts after enough silence. Onsets are transitions, not wrong notes.
            if lastValid.map({ frame.timestamp - $0 - config.frameDuration >= config.voiceGap }) ?? true {
                onset = frame.timestamp
            }
            lastValid = frame.timestamp
            target = rule.target(for: hz, a4: a4)
            cents = target.map {
                PitchMath.cents(hz, relativeTo: PitchMath.hz(fromMidi: Double($0), a4: a4))
            }
        } else if case let .note(midi) = rule {
            target = midi
        }

        let inOnset = onset.map { frame.timestamp < $0 + config.onsetIgnore } ?? false
        let scored = ScoredFrame(frame: frame, targetMidi: target, cents: cents, counted: !inOnset)
        frames.append(scored)
        isSuccess = isSuccess || meetsCriterion(at: frame.timestamp)
        return scored
    }

    public func stats() -> StepStats {
        StepStats.compute(frames, thresholds: thresholds, a4: a4, frameDuration: config.frameDuration)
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
