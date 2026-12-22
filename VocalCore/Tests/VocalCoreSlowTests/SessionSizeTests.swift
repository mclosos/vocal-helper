import Foundation
import Testing
@testable import VocalCore

struct SessionSizeTests {
    /// Ten minutes of frames at a hop of 512 samples and 48 kHz.
    @Test func tenMinuteSessionEncodes() throws {
        let frames = (0..<56_250).map { index in
            let timestamp = Double(index) * 512 / 48000
            let frame = PitchFrame(
                timestamp: timestamp, hz: 220.123456789, confidence: 0.987654321, rms: 0.123456,
                isClipped: false, isValid: true
            )
            return ScoredFrame(frame: frame, targetMidi: 57, cents: 0.971234567, counted: true)
        }
        let step = Step(rule: .note(midi: 57))
        let attempt = Attempt(
            id: UUID(), stepID: step.id, frames: frames,
            stats: StepStats.compute(frames, thresholds: Thresholds(), a4: 440, frameDuration: 512.0 / 48000),
            end: .manual
        )
        let record = SessionRecord(
            id: UUID(), startedAt: Date(), mode: "single", exerciseName: "Single note", steps: [step],
            settings: TrainerSettings(), frameDuration: 512.0 / 48000, attempts: [attempt]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(record)
        print("Ten-minute session JSON: \(data.count) bytes")
        #expect(data.count > 0)
    }
}
