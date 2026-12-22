import Foundation
import Observation
import VocalCore

enum TrainerMode: String, CaseIterable {
    case single, sequence, scale

    var title: String {
        switch self {
        case .single: "Single note"
        case .sequence: "Sequence"
        case .scale: "Scale"
        }
    }
}

/// Wires audio input, analysis, the reference player and the exercise together. Views read only this.
@MainActor
@Observable
final class TrainerModel {
    struct Display: Equatable {
        var hz: Double?
        var noteName: String?
        var detectedMidi: Int?
        /// The note `cents` is measured against.
        var targetMidi: Int?
        /// Smoothed, relative to the target.
        var cents: Double?
        /// Linear RMS.
        var level: Float = 0
        var isClipped = false
    }

    private(set) var audioState = AudioInputState.stopped
    private(set) var display = Display()
    private(set) var inputDevices: [InputDevice] = []
    private(set) var defaultInputDevice: InputDevice?
    private(set) var mode = TrainerMode.single
    /// The target of the single-note mode.
    private(set) var selectedMidi = 57
    private(set) var sequence = NoteSequence.presets[0]
    /// The allowed notes of the scale mode.
    private(set) var scale = ScaleSet.presets[0]
    private(set) var phase = ExercisePhase.idle
    private(set) var steps: [Step] = []
    private(set) var currentIndex = 0
    /// Attempts at the current exercise, in order.
    private(set) var attempts: [Attempt] = []

    /// The report on screen.
    var report: SessionRecord?
    /// Attempts since the session began; it outlives target changes in the single-note mode.
    private(set) var sessionAttempts: [Attempt] = []
    var userSequences: [NoteSequence]? { library.sequences }
    var userScales: [ScaleSet]? { library.scales }
    /// A problem with files, recording or the reference tone, until dismissed.
    var warning: String?
    var settings: TrainerSettings {
        didSet { settingsChanged(from: oldValue) }
    }
    /// Channels of the device that is or would be captured.
    var channelCount: Int {
        let chosen = settings.inputDevice.map { chosen in inputDevices.first { $0.uid == chosen.uid } ?? chosen }
        return (chosen ?? defaultInputDevice)?.channelCount ?? 1
    }
    /// Set while the chosen channel does not exist on the device and the first one is used instead.
    var unavailableChannel: Int? {
        guard case let .running(_, _, channel, _) = audioState, channel != settings.inputChannel else { return nil }
        return settings.inputChannel
    }

    var targetMidi: Int? {
        switch mode {
        case .single: selectedMidi
        case .sequence: steps.indices.contains(currentIndex) ? Self.note(of: steps[currentIndex]) : nil
        // Follows the voice.
        case .scale: display.targetMidi
        }
    }

    /// The sequence must not change under a live attempt.
    var canEditSequence: Bool { phase != .listening }

    private let store = SettingsStore()
    private let storage = Storage()
    private let input = AudioInput()
    private let referencePlayer = ReferencePlayer()
    private let library = Library()
    private var log = SessionLog()
    @ObservationIgnored private lazy var recording = SessionRecording { [weak self] in self?.warning = $0 }
    private var analyzer: PitchAnalyzer?
    private var frameTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    /// Changes on every frame, so views observe the properties copied out of it instead.
    @ObservationIgnored private var engine: ExerciseEngine
    private var smoother = MedianSmoother()
    private var clippedSinceLastPublish = false
    private var lastPublished = -TimeInterval.infinity
    /// UI refresh period; analysis and grading run on every hop.
    private let publishInterval: TimeInterval = 0.033

    init() {
        let settings = store.load()
        self.settings = settings
        engine = ExerciseEngine(steps: [], settings: settings, frameDuration: 512.0 / 48000)
        selectedMidi = settings.clampedToKeyboard(selectedMidi)
        rebuildEngine()
        library.load { [weak self] in self?.warning = $0 }
        input.onStateChange = { [weak self] state in
            self?.audioStateChanged(to: state)
        }
        input.onDevicesChange = { [weak self] in self?.devicesChanged() }
        devicesChanged()
    }

    static func note(of step: Step) -> Int? {
        switch step.rule {
        case let .note(midi): midi
        case .scale: nil
        }
    }

    // MARK: - Actions

    func setMode(_ mode: TrainerMode) {
        guard mode != self.mode else { return }
        leaveExercise()
        self.mode = mode
        rebuildEngine()
    }

    /// A key was clicked.
    func tapKey(_ midi: Int) {
        switch mode {
        case .single:
            selectTarget(midi)
            playTarget()
        case .sequence:
            guard canEditSequence else { return }
            editSequence { $0.append(midi) }
            preview(midi)
        case .scale:
            preview(midi)
        }
    }

    func shiftTarget(by semitones: Int) {
        selectTarget(settings.clampedToKeyboard(selectedMidi + semitones))
    }

    /// Plays the target, then listens.
    func playTarget() {
        // Scale practice has no target to play.
        guard mode != .scale, let midi = targetMidi else { return }
        beginSession()
        play { [self] in
            await ensureInput()
            guard !Task.isCancelled else { return }
            updateEngine { $0.referenceStarted() }
            await playTone(midi)
            guard !Task.isCancelled else { return }
            endReference(listen: referencePlayed())
        }
    }

    /// Plays the whole sequence as an example; it is never graded.
    func playSequence() {
        let notes = sequence.notes
        guard !notes.isEmpty else { return }
        play { [self] in
            updateEngine { $0.referenceStarted() }
            await referencePlayer.playSequence(
                notes,
                a4: settings.a4,
                volume: settings.referenceVolume,
                noteDuration: settings.referenceDuration
            )
            guard !Task.isCancelled else { return }
            endReference(listen: referencePlayed())
        }
    }

    /// Listens without playing the reference.
    func startListening() {
        beginSession()
        play { [self] in
            await ensureInput()
            guard !Task.isCancelled else { return }
            // Without a microphone there is nothing to wait for.
            updateEngine { isRunning ? $0.startListening() : $0.stop() }
        }
    }

    /// Ends the attempt and turns the microphone off.
    func stop() {
        cancelPlayback()
        updateEngine { $0.stop() }
        input.stop()
    }

    /// Starts a new attempt right away.
    func repeatStep() {
        updateEngine { $0.repeatCurrent() }
        startListening()
    }

    func selectStep(_ index: Int) {
        move(to: index) { $0.select(index: index) }
    }

    func previousStep() {
        move(to: currentIndex - 1) { $0.previous() }
    }

    func nextStep() {
        move(to: currentIndex + 1) { $0.next() }
    }

    private func move(to index: Int, _ change: (inout ExerciseEngine) -> Void) {
        // An arrow key past either end must not cut off the reference that is playing.
        guard steps.indices.contains(index) else { return }
        cancelPlayback()
        updateEngine(change)
    }

    func removeNote(at index: Int) {
        guard canEditSequence else { return }
        editSequence { $0.remove(at: index) }
    }

    func moveNote(from source: Int, to target: Int) {
        guard canEditSequence, source != target else { return }
        // Dropping on a later card places the note after it.
        editSequence { $0.move(from: [source], to: source < target ? target + 1 : target) }
    }

    func load(_ sequence: NoteSequence) {
        leaveExercise()
        self.sequence = sequence
        rebuildEngine()
    }

    func newSequence() {
        load(NoteSequence.untitled(besides: userSequences ?? []))
    }

    /// The steps stay the same, so the results and the session are kept. Allowed while listening:
    /// that can begin while the new name is being typed.
    func renameSequence(to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != sequence.name else { return }
        var renamed = sequence.detachedFromPreset()
        renamed.name = name
        sequence = renamed
        library.keep(renamed)
    }

    func deleteSequence(_ id: NoteSequence.ID) {
        guard canEditSequence else { return }
        library.deleteSequence(id)
        if sequence.id == id {
            load(NoteSequence.presets[0])
        }
    }

    func deleteScale(_ id: ScaleSet.ID) {
        library.deleteScale(id)
        if scale.id == id {
            load(ScaleSet.presets[0])
        }
    }

    func load(_ scale: ScaleSet) {
        replaceScale(with: scale)
    }

    /// Editing a preset makes a copy of it.
    func editScale(_ edit: (inout ScaleSet) -> Void) {
        var edited = scale
        edit(&edited)
        guard edited != scale else { return }
        let own = edited.asOwn(besides: userScales ?? [])
        replaceScale(with: own)
        library.keep(own)
    }

    func retryAudio() {
        Task { await input.start(device: settings.inputDevice, channel: settings.inputChannel) }
    }

    // MARK: - Session

    /// The window or the app is closing: keep the open session and turn the microphone off.
    func shutDown() {
        abandonAttempt()
        closeSession()
        input.stop()
        rebuildEngine()
    }

    var canEndSession: Bool { !sessionAttempts.isEmpty || phase == .listening }

    /// Shows the session so far without ending it.
    func showReport() {
        report = snapshot()
    }

    func endSession() {
        cancelPlayback()
        updateEngine { $0.stop() }
        report = closeSession()
        rebuildEngine()
    }

    /// Whether the steps of a report are still the ones of the current exercise.
    func canRetry(_ session: SessionRecord) -> Bool {
        session.mode == mode.rawValue
            && (mode == .single || (mode == .sequence && session.steps.map(\.rule) == steps.map(\.rule)))
    }

    func retry(_ session: SessionRecord, step index: Int) {
        guard canRetry(session), session.steps.indices.contains(index) else { return }
        if mode == .sequence {
            selectStep(index)
        } else if let midi = Self.note(of: session.steps[index]) {
            selectTarget(midi)
        }
    }

    private func beginSession() {
        if log.begin(at: Date()) {
            updateRecording()
        }
    }

    // MARK: - Recording

    /// Records while the option is on, a session is open and audio is coming in.
    private func updateRecording() {
        guard settings.recordRawAudio, log.startedAt != nil, let analyzer,
              case let .running(sampleRate, _, _, _) = audioState
        else {
            recording.pause()
            return
        }
        recording.start(sessionID: log.id, analyzer: analyzer, sampleRate: sampleRate)
    }

    /// `nil` while nothing has been sung.
    private func snapshot() -> SessionRecord? {
        let exerciseName = switch mode {
        case .single: "Single note"
        case .sequence: sequence.name
        case .scale: scale.name
        }
        return log.record(
            mode: mode.rawValue,
            exerciseName: exerciseName,
            steps: mode == .single ? nil : steps,
            settings: settings,
            frameDuration: engine.frameDuration
        )
    }

    /// Saves the session and starts over.
    @discardableResult
    private func closeSession() -> SessionRecord? {
        var session = snapshot()
        let audioFileName = recording.finish(keeping: session != nil)
        session?.audioFileName = audioFileName
        if let session {
            do {
                try storage.saveSession(session)
            } catch {
                warning = "Cannot save the session: \(error.localizedDescription)"
            }
        }
        log = SessionLog()
        sessionAttempts = []
        return session
    }

    // MARK: - Exercise

    private var isRunning: Bool {
        if case .running = audioState { true } else { false }
    }

    private func ensureInput() async {
        // When following the system input, only the user may move on after a disconnection, with the button
        // that says so. A chosen device can be tried again: nothing else would be opened.
        if case .deviceDisconnected = audioState, settings.inputDevice == nil { return }
        if !isRunning {
            await input.start(device: settings.inputDevice, channel: settings.inputChannel)
        }
    }

    /// Replaces whatever the previous action was still doing.
    private func play(_ action: @escaping @MainActor () async -> Void) {
        cancelPlayback()
        playbackTask = Task { await action() }
    }

    private func cancelPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        referencePlayer.stop()
        updateEngine { $0.referenceInterrupted() }
    }

    private func playTone(_ midi: Int) async {
        await referencePlayer.play(
            midi: midi,
            a4: settings.a4,
            volume: settings.referenceVolume,
            duration: settings.referenceDuration
        )
    }

    /// Plays a note without grading it; a scale practice that was running goes on afterwards.
    private func preview(_ midi: Int) {
        play { [self] in
            updateEngine { $0.referenceStarted() }
            await playTone(midi)
            guard !Task.isCancelled else { return }
            _ = referencePlayed()
            updateEngine { isRunning ? $0.previewEnded() : $0.stop() }
        }
    }

    /// Says why the reference was silent, if it was.
    private func referencePlayed() -> Bool {
        guard let error = referencePlayer.lastError else { return true }
        warning = "Cannot play the reference: \(error)"
        return false
    }

    private func endReference(listen: Bool) {
        if listen, isRunning {
            updateEngine { $0.referenceEnded() }
        } else {
            updateEngine { $0.stop() }
        }
    }

    /// Records a live attempt before the exercise is replaced, and ends the session with it.
    private func leaveExercise() {
        abandonAttempt()
        closeSession()
    }

    private func abandonAttempt() {
        cancelPlayback()
        updateEngine { $0.repeatCurrent() }
    }

    private func selectTarget(_ midi: Int) {
        guard midi != selectedMidi else { return }
        // Only the single-note exercise is made of the target: others must keep their steps.
        guard mode == .single else {
            selectedMidi = midi
            return
        }
        // A reference that is still playing belongs to the old target. The session goes on.
        abandonAttempt()
        selectedMidi = midi
        rebuildEngine()
    }

    private func editSequence(_ edit: (inout NoteSequence) -> Void) {
        leaveExercise()
        var edited = sequence
        edit(&edited)
        sequence = edited.detachedFromPreset()
        rebuildEngine()
        library.keep(sequence)
    }

    /// Practice goes on with the new set if it was running.
    private func replaceScale(with scale: ScaleSet) {
        let resumes = engine.isPracticing
        leaveExercise()
        self.scale = scale
        rebuildEngine()
        if resumes {
            updateEngine { $0.startListening() }
        }
    }

    private func rebuildEngine() {
        let newSteps = switch mode {
        case .single: [log.step(forNote: selectedMidi)]
        case .sequence: sequence.makeSteps()
        case .scale: [Step(rule: .scale(scale))]
        }
        engine = ExerciseEngine(steps: newSteps, settings: settings, frameDuration: engine.frameDuration)
        steps = newSteps
        currentIndex = 0
        phase = .idle
        attempts = []
        display.cents = nil
    }

    private func updateEngine(_ change: (inout ExerciseEngine) -> Void) {
        change(&engine)
        if phase != engine.phase {
            phase = engine.phase
            // Listening can also start on its own, for example after a sequence was played.
            if phase == .listening {
                beginSession()
            }
        }
        if currentIndex != engine.currentIndex {
            currentIndex = engine.currentIndex
        }
        if attempts.count != engine.attempts.count {
            let new = engine.attempts.dropFirst(attempts.count)
            attempts = engine.attempts
            log.add(new, of: steps)
            sessionAttempts = log.attempts
        }
    }

    private func settingsChanged(from old: TrainerSettings) {
        guard settings != old else { return }
        store.save(settings)
        engine.settings = settings
        if settings.recordRawAudio != old.recordRawAudio {
            updateRecording()
        }
        if settings.keyboardLowMidi != old.keyboardLowMidi || settings.keyboardHighMidi != old.keyboardHighMidi {
            selectTarget(settings.clampedToKeyboard(selectedMidi))
        }
        // Also in error states, so that a later automatic restart uses the new choice.
        let inputChanged = settings.inputDevice?.uid != old.inputDevice?.uid
            || settings.inputChannel != old.inputChannel
        if inputChanged, audioState != .stopped {
            retryAudio()
        }
    }

    // MARK: - Audio

    private func devicesChanged() {
        inputDevices = input.devices
        defaultInputDevice = input.defaultDevice
    }

    private func audioStateChanged(to state: AudioInputState) {
        audioState = state
        stopAnalysis()
        // Timestamps restart with the analyzer, so a live attempt cannot continue.
        if phase == .listening {
            updateEngine { $0.stop() }
        }
        guard case let .running(sampleRate, _, _, _) = state else { return }

        let config = AnalysisConfig.forSampleRate(sampleRate, minHz: settings.gate.minHz)
        engine.frameDuration = Double(config.hopSize) / sampleRate
        let analyzer = PitchAnalyzer(ring: input.ring, sampleRate: sampleRate, gate: settings.gate, config: config)
        self.analyzer = analyzer
        updateRecording()
        let frames = analyzer.frames()
        frameTask = Task { [weak self] in
            for await frame in frames {
                guard !Task.isCancelled else { return }
                self?.handle(frame)
            }
        }
    }

    private func stopAnalysis() {
        frameTask?.cancel()
        frameTask = nil
        recording.pause()
        analyzer?.stop()
        analyzer = nil
        smoother.reset()
        clippedSinceLastPublish = false
        lastPublished = -.infinity
        display = Display()
    }

    private func handle(_ frame: PitchFrame) {
        updateEngine { $0.add(frame) }

        // The reference must not show up as singing. The smoother sees every frame; publishing is throttled.
        let isSinging = frame.isValid && phase != .playingReference
        let hz = smoother.add(isSinging ? frame.hz : nil)
        clippedSinceLastPublish = clippedSinceLastPublish || frame.isClipped
        guard frame.timestamp - lastPublished >= publishInterval else { return }
        lastPublished = frame.timestamp

        var display = Display(hz: hz, level: frame.rms, isClipped: clippedSinceLastPublish)
        clippedSinceLastPublish = false
        if let hz {
            let midi = PitchMath.nearestMidi(toHz: hz, a4: settings.a4)
            display.detectedMidi = midi
            display.noteName = PitchMath.noteName(midi: midi)
            display.targetMidi = mode == .scale
                ? scale.nearestAllowedMidi(toHz: hz, a4: settings.a4)
                : targetMidi
            if let targetMidi = display.targetMidi {
                let target = PitchMath.hz(fromMidi: Double(targetMidi), a4: settings.a4)
                display.cents = PitchMath.cents(hz, relativeTo: target)
            }
        }
        self.display = display
    }
}
