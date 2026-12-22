import Foundation

public struct Step: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var rule: TargetRule

    public init(id: UUID = UUID(), rule: TargetRule) {
        self.id = id
        self.rule = rule
    }
}

public enum AttemptEnd: String, Sendable, Codable {
    case success, manual, timeout
}

public struct Attempt: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var stepID: UUID
    public var frames: [ScoredFrame]
    public var stats: StepStats
    public var end: AttemptEnd
}

public enum ExercisePhase: Sendable, Equatable {
    case idle, playingReference, listening, finished
}

/// The exercise state machine. It knows nothing about audio devices; time comes from frame timestamps.
public struct ExerciseEngine: Sendable {
    /// Frames this soon after the reference are dropped: they may still hold its sound,
    /// because analysis lags about 50 ms behind the speaker and the tone needs time to die away.
    private static let referenceTail: TimeInterval = 0.15

    /// Changes apply from the next attempt on; a live one keeps the values it started with.
    public var settings: TrainerSettings
    public var frameDuration: TimeInterval
    private var skipsReferenceTail = false
    /// Timestamp of the first frame of the current listening phase.
    private var listeningStart: TimeInterval?

    public private(set) var steps: [Step]
    public private(set) var currentIndex = 0
    public private(set) var phase = ExercisePhase.idle
    /// All attempts, in order.
    public private(set) var attempts: [Attempt] = []
    /// The live attempt, only while listening.
    public private(set) var currentEvaluator: StepEvaluator?

    public init(steps: [Step], settings: TrainerSettings, frameDuration: TimeInterval) {
        precondition(!steps.isEmpty, "An exercise needs at least one step")
        self.steps = steps
        self.settings = settings
        self.frameDuration = frameDuration
    }

    public mutating func referenceStarted() {
        abandonAttempt()
        phase = .playingReference
    }

    /// Ignored unless the reference is playing, so that a stopped playback does not start listening.
    public mutating func referenceEnded() {
        guard phase == .playingReference else { return }
        listen(skippingReferenceTail: true)
    }

    /// Start without playing the reference.
    public mutating func startListening() {
        guard phase != .listening else { return }
        listen(skippingReferenceTail: false)
    }

    public mutating func add(_ frame: PitchFrame) {
        guard phase == .listening else { return }
        let start = listeningStart ?? frame.timestamp
        listeningStart = start
        if skipsReferenceTail, frame.timestamp < start + Self.referenceTail { return }

        currentEvaluator?.add(frame)
        if currentEvaluator?.isSuccess == true {
            finishAttempt(.success)
            phase = .finished
        } else if let timeout = settings.stepTimeout, frame.timestamp - start >= timeout {
            finishAttempt(.timeout)
            phase = .idle
        }
    }

    /// Manual end: records the actual result, even an empty one.
    public mutating func stop() {
        if phase == .listening {
            finishAttempt(.manual)
        }
        phase = .idle
    }

    /// Makes the current step ready for a new attempt.
    public mutating func repeatCurrent() {
        abandonAttempt()
        phase = .idle
    }

    private mutating func listen(skippingReferenceTail: Bool) {
        skipsReferenceTail = skippingReferenceTail
        listeningStart = nil
        currentEvaluator = StepEvaluator(
            rule: steps[currentIndex].rule,
            thresholds: settings.thresholds,
            a4: settings.a4,
            config: EvaluatorConfig(settings: settings, frameDuration: frameDuration)
        )
        phase = .listening
    }

    /// Leaving a live attempt keeps it if the singer was heard: errors must not vanish.
    private mutating func abandonAttempt() {
        if let currentEvaluator, currentEvaluator.stats().validFrames > 0 {
            finishAttempt(.manual)
        }
        currentEvaluator = nil
    }

    private mutating func finishAttempt(_ end: AttemptEnd) {
        guard let evaluator = currentEvaluator else { return }
        attempts.append(Attempt(
            id: UUID(),
            stepID: steps[currentIndex].id,
            frames: evaluator.frames,
            stats: evaluator.stats(),
            end: end
        ))
        currentEvaluator = nil
    }
}
