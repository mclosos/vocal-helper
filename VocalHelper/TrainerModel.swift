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
    /// Channels of the current input device; kept while stopped so the picker stays usable.
    private(set) var channelCount = 1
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
    /// Single-note steps of the session, one per note, in the order they were first sung.
    private var sessionSteps: [Step] = []
    private var singleSteps: [Int: Step] = [:]
    private var sessionID = UUID()
    private var sessionStartedAt: Date?
    private var recorder: AudioRecorder?
    /// Files recorded in this session.
    private var recordings: [String] = []
    private var recordingFailed = false
    /// The user's own sequences and scales; `nil` if their file could not be read, so it is never overwritten.
    private(set) var userSequences: [NoteSequence]?
    private(set) var userScales: [ScaleSet]?
    /// A problem with files, recording or the reference tone, until dismissed.
    var warning: String?
    var settings: TrainerSettings {
        didSet { settingsChanged(from: oldValue) }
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
    private var analyzer: PitchAnalyzer?
    private var frameTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    /// Set while a key preview has interrupted a scale practice that goes on afterwards.
    private var resumesPractice = false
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
        loadLibrary()
        input.onStateChange = { [weak self] state in
            self?.audioStateChanged(to: state)
        }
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
            guard !Task.isCancelled, isRunning else { return }
            updateEngine { $0.startListening() }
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
        // An arrow key past either end must not cut off the reference that is playing.
        guard steps.indices.contains(index) else { return }
        cancelPlayback()
        updateEngine { $0.select(index: index) }
    }

    func previousStep() {
        selectStep(currentIndex - 1)
    }

    func nextStep() {
        selectStep(currentIndex + 1)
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
        let names = Set((userSequences ?? []).map(\.name))
        var number = 1
        while names.contains("Sequence \(number)") { number += 1 }
        load(NoteSequence(name: "Sequence \(number)"))
    }

    func deleteSequence(_ id: NoteSequence.ID) {
        guard canEditSequence, var saved = userSequences else { return }
        saved.removeAll { $0.id == id }
        userSequences = saved
        save { try storage.saveSequences(saved) }
        if sequence.id == id {
            load(NoteSequence.presets[0])
        }
    }

    func deleteScale(_ id: ScaleSet.ID) {
        guard var saved = userScales else { return }
        saved.removeAll { $0.id == id }
        userScales = saved
        save { try storage.saveScales(saved) }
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
        if ScaleSet.presets.contains(where: { $0.id == edited.id }) {
            edited.id = UUID()
            if ScaleSet.presets.contains(where: { $0.name == edited.name }) {
                edited.name += " (edited)"
            }
        }
        if edited.name == "Custom" {
            // Numbered, so that saved sets can be told apart; an edited set keeps its number.
            let saved = userScales ?? []
            let own = saved.first { $0.id == edited.id && $0.name.hasPrefix("Custom ") }
            edited.name = own?.name ?? "Custom \(saved.filter { $0.name.hasPrefix("Custom ") }.count + 1)"
        }
        replaceScale(with: edited)
        saveScale(edited)
    }

    func retryAudio() {
        Task { await input.start(channel: settings.inputChannel) }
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
        if sessionStartedAt == nil {
            sessionID = UUID()
            sessionStartedAt = Date()
            updateRecording()
        }
    }

    // MARK: - Recording

    /// Records while the option is on, a session is open and audio is coming in.
    private func updateRecording() {
        let wanted = settings.recordRawAudio && sessionStartedAt != nil && !recordingFailed
        guard wanted, let analyzer, case let .running(sampleRate, _, _, _) = audioState else {
            stopRecording()
            return
        }
        guard recorder == nil else { return }
        // A new part for every restart, so that nothing has to be resampled.
        let suffix = recordings.isEmpty ? "" : "-\(recordings.count + 1)"
        let name = "\(sessionID.uuidString)\(suffix).caf"
        do {
            let recorder = try AudioRecorder(url: storage.audioURL(named: name), sampleRate: sampleRate) {
                [weak self] message in
                Task { @MainActor in self?.failRecording(message) }
            }
            self.recorder = recorder
            recordings.append(name)
            analyzer.setSink { recorder.write($0) }
        } catch {
            failRecording(error.localizedDescription)
        }
    }

    private func stopRecording() {
        analyzer?.setSink(nil)
        recorder = nil
    }

    private func failRecording(_ message: String) {
        recordingFailed = true
        stopRecording()
        warning = "Recording stopped: \(message)"
    }

    /// `nil` while nothing has been sung.
    private func snapshot() -> SessionRecord? {
        guard !sessionAttempts.isEmpty else { return nil }
        let exerciseName = switch mode {
        case .single: "Single note"
        case .sequence: sequence.name
        case .scale: scale.name
        }
        return SessionRecord(
            id: sessionID,
            startedAt: sessionStartedAt ?? Date(),
            mode: mode.rawValue,
            exerciseName: exerciseName,
            steps: mode == .single ? sessionSteps : steps,
            settings: settings,
            frameDuration: engine.frameDuration,
            attempts: sessionAttempts
        )
    }

    /// Saves the session and starts over.
    @discardableResult
    private func closeSession() -> SessionRecord? {
        stopRecording()
        var session = snapshot()
        session?.audioFileName = recordings.first
        if let session {
            save { try storage.saveSession(session) }
        } else {
            storage.deleteAudio(named: recordings)
        }
        recordings = []
        recordingFailed = false
        sessionStartedAt = nil
        sessionAttempts = []
        sessionSteps = []
        singleSteps = [:]
        return session
    }

    // MARK: - Exercise

    private var isRunning: Bool {
        if case .running = audioState { true } else { false }
    }

    private func ensureInput() async {
        // After a disconnection only the user may move to another device, with the button that says so.
        if case .deviceDisconnected = audioState { return }
        if !isRunning {
            await input.start(channel: settings.inputChannel)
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
        resumesPractice = false
        referencePlayer.stop()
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
        let resumes = mode == .scale && isPracticing
        play { [self] in
            updateEngine { $0.referenceStarted() }
            await playTone(midi)
            guard !Task.isCancelled else { return }
            resumesPractice = false
            _ = referencePlayed()
            endReference(listen: resumes)
        }
        // After `play`, which clears it.
        resumesPractice = resumes
    }

    /// Listening, or about to again once a preview ends.
    private var isPracticing: Bool {
        phase == .listening || resumesPractice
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
        // Editing a preset makes a copy of it.
        if NoteSequence.presets.contains(where: { $0.id == edited.id }) {
            edited.id = UUID()
            edited.name += " (edited)"
        }
        sequence = edited
        rebuildEngine()
        saveSequence(edited)
    }

    // MARK: - Library

    private func loadLibrary() {
        do {
            userSequences = try storage.loadSequences()
        } catch {
            warning = "Cannot read saved sequences, so changes to them are not saved: \(error.localizedDescription)"
        }
        do {
            userScales = try storage.loadScales()
        } catch {
            warning = "Cannot read saved scales, so changes to them are not saved: \(error.localizedDescription)"
        }
    }

    private func saveSequence(_ sequence: NoteSequence) {
        guard var saved = userSequences else { return }
        if let index = saved.firstIndex(where: { $0.id == sequence.id }) {
            saved[index] = sequence
        } else {
            saved.append(sequence)
        }
        userSequences = saved
        save { try storage.saveSequences(saved) }
    }

    private func saveScale(_ scale: ScaleSet) {
        guard var saved = userScales else { return }
        if let index = saved.firstIndex(where: { $0.id == scale.id }) {
            saved[index] = scale
        } else {
            saved.append(scale)
        }
        userScales = saved
        save { try storage.saveScales(saved) }
    }

    private func save(_ write: () throws -> Void) {
        do {
            try write()
        } catch {
            warning = "Cannot save: \(error.localizedDescription)"
        }
    }

    /// Practice goes on with the new set if it was running.
    private func replaceScale(with scale: ScaleSet) {
        let resumes = isPracticing
        leaveExercise()
        self.scale = scale
        rebuildEngine()
        if resumes {
            updateEngine { $0.startListening() }
        }
    }

    private func rebuildEngine() {
        let newSteps = switch mode {
        case .single: [singleStep(selectedMidi)]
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

    /// The same step for the same note, so that its attempts add up in the report.
    private func singleStep(_ midi: Int) -> Step {
        let step = singleSteps[midi] ?? Step(rule: .note(midi: midi))
        singleSteps[midi] = step
        return step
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
            sessionAttempts += new
            if mode == .single {
                for step in steps where new.contains(where: { $0.stepID == step.id })
                    && !sessionSteps.contains(where: { $0.id == step.id }) {
                    sessionSteps.append(step)
                }
            }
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
        // Also in error states, so that a later automatic restart uses the new channel.
        if settings.inputChannel != old.inputChannel, audioState != .stopped {
            retryAudio()
        }
    }

    // MARK: - Audio

    private func audioStateChanged(to state: AudioInputState) {
        audioState = state
        stopAnalysis()
        // Timestamps restart with the analyzer, so a live attempt cannot continue.
        if phase == .listening {
            updateEngine { $0.stop() }
        }
        guard case let .running(sampleRate, channelCount, _, _) = state else { return }
        self.channelCount = channelCount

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
        stopRecording()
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
