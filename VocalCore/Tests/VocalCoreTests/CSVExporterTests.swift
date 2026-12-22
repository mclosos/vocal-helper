import Testing
@testable import VocalCore

struct CSVExporterTests {
    @Test func theTargetFrequencyFollowsTheTuningOfTheAttempt() {
        var record = Synthetic.record(cents: [0])
        record.attempts[0].a4 = 432
        #expect(CSVExporter.csv(record).contains(",57,216.000000,"))
        #expect(record.tunings == [432])
    }

    @Test func oneRowPerFrame() {
        var record = Synthetic.record(cents: [])
        let valid = PitchFrame(
            timestamp: 0.5, hz: 220.5, confidence: 0.75, rms: 0.25, isClipped: false, isValid: true
        )
        let silent = PitchFrame(timestamp: 0.625, hz: nil, confidence: 0, rms: 0, isClipped: false, isValid: false)
        record.attempts[0].frames = [
            ScoredFrame(frame: valid, targetMidi: 57, cents: 3.5, counted: true),
            ScoredFrame(frame: silent, targetMidi: nil, cents: nil, counted: false),
        ]
        let ids = "\(record.attempts[0].stepID.uuidString),\(record.attempts[0].id.uuidString)"

        #expect(CSVExporter.csv(record) == """
            timestamp,step_id,attempt_id,target_midi,target_hz,estimated_hz,cents,confidence,rms,valid,counted
            0.500000,\(ids),57,220.000000,220.500000,3.500000,0.750000,0.250000,1,1
            0.625000,\(ids),,,,,0.000000,0.000000,0,0

            """)
    }
}
