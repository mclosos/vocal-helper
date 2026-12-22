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
    /// The tuning the cents were measured with: it can change between attempts.
    /// `nil` in sessions saved before it was recorded.
    public var a4: Double?
    /// Hop size / sample rate, which changes with the input device.
    /// `nil` in sessions saved before it was recorded.
    public var frameDuration: TimeInterval?
}

public extension Sequence where Element == Attempt {
    /// All attempts at a step, in order.
    func attempts(for stepID: Step.ID) -> [Attempt] {
        filter { $0.stepID == stepID }
    }

    func latest(for stepID: Step.ID) -> Attempt? {
        attempts(for: stepID).last
    }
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
    /// Set while a reference has interrupted scale practice, until listening starts or the user moves on.
    private var practiceInterrupted = false
    /// Set when the step changes, until listening starts for the new one.
    private var stepChanged = false
    private var lastTimestamp: TimeInterval = 0
    /// Last time the singer was heard, outside the reference.
    private var lastVoiced: TimeInterval?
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
        self.steps = steps
        self.settings = settings
        self.frameDuration = frameDuration
    }

    /// Scale practice is running, or waits for a reference to end.
    public var isPracticing: Bool {
        practiceInterrupted || (phase == .listening && currentStep?.rule.isContinuous == true)
    }

    public var currentStep: Step? {
        steps.indices.contains(currentIndex) ? steps[currentIndex] : nil
    }

    public mutating func referenceStarted() {
        practiceInterrupted = isPracticing
        abandonAttempt()
        // The reference separates the notes, so nothing is being held afterwards.
        lastVoiced = nil
        phase = .playingReference
    }

    /// Ignored unless the reference is playing, so that a stopped playback does not start listening.
    public mutating func referenceEnded() {
        guard phase == .playingReference else { return }
        listen(skippingReferenceTail: true)
    }

    /// The reference was cut off and nothing follows it: nobody must be left waiting for it.
    public mutating func referenceInterrupted() {
        guard phase == .playingReference else { return }
        phase = .idle
    }

    /// A note played just to be heard: only interrupted practice goes on after it.
    public mutating func previewEnded() {
        guard phase == .playingReference else { return }
        if practiceInterrupted {
            listen(skippingReferenceTail: true)
        } else {
            phase = .idle
        }
    }

    /// Start without playing the reference.
    public mutating func startListening() {
        guard phase != .listening else { return }
        listen(skippingReferenceTail: false)
    }

    public mutating func add(_ frame: PitchFrame) {
        lastTimestamp = frame.timestamp
        if frame.isValid, phase != .playingReference {
            lastVoiced = frame.timestamp
        }
        guard phase == .listening else { return }
        let start = listeningStart ?? frame.timestamp
        listeningStart = start
        if skipsReferenceTail, frame.timestamp < start + Self.referenceTail { return }

        currentEvaluator?.add(frame)
        guard currentStep?.rule.isContinuous == false else { return }
        if currentEvaluator?.isSuccess == true {
            finishAttempt(.success)
            succeeded()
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
        practiceInterrupted = false
        lastVoiced = nil
    }

    public mutating func next() {
        select(index: currentIndex + 1)
    }

    public mutating func previous() {
        select(index: currentIndex - 1)
    }

    /// Moves to a step, recording a live attempt as it is. An index out of range is ignored.
    public mutating func select(index: Int) {
        guard steps.indices.contains(index) else { return }
        if phase == .listening {
            finishAttempt(.manual)
        }
        stepChanged = stepChanged || index != currentIndex
        currentIndex = index
        phase = .idle
        practiceInterrupted = false
    }

    /// Makes the current step ready for a new attempt.
    public mutating func repeatCurrent() {
        abandonAttempt()
        phase = .idle
        practiceInterrupted = false
    }

    private mutating func succeeded() {
        if currentIndex == steps.count - 1 {
            phase = .finished
        } else if settings.autoAdvance {
            currentIndex += 1
            stepChanged = true
            listen(skippingReferenceTail: false)
        } else {
            phase = .idle
        }
    }

    private mutating func listen(skippingReferenceTail: Bool) {
        practiceInterrupted = false
        guard let step = currentStep else {
            phase = .idle
            return
        }
        let config = EvaluatorConfig(settings: settings, frameDuration: frameDuration)
        let isHeld = lastVoiced.map { lastTimestamp - $0 < config.voiceGap } ?? false
        let requireFreshOnset = stepChanged && isHeld
        stepChanged = false
        skipsReferenceTail = skippingReferenceTail
        listeningStart = nil
        currentEvaluator = StepEvaluator(
            rule: step.rule,
            thresholds: settings.thresholds,
            a4: settings.a4,
            config: config,
            requireFreshOnset: requireFreshOnset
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
            end: end,
            a4: evaluator.a4,
            frameDuration: evaluator.frameDuration
        ))
        currentEvaluator = nil
    }
}
