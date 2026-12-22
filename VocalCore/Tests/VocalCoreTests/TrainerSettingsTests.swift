import Foundation
import Testing
@testable import VocalCore

struct TrainerSettingsTests {
    private func decode(_ json: String) throws -> TrainerSettings {
        try JSONDecoder().decode(TrainerSettings.self, from: Data(json.utf8))
    }

    @Test(arguments: [(57, 57), (46, 47), (69, 64)])
    func clampingToTheKeyboard(midi: Int, expected: Int) {
        #expect(TrainerSettings().clampedToKeyboard(midi) == expected)
    }

    @Test func codableRoundTrip() throws {
        var settings = TrainerSettings()
        settings.a4 = 442
        settings.thresholds = Thresholds(green: 10, red: 30)
        settings.gate.minRMS = 0.02
        settings.inputChannel = 1
        settings.referenceVolume = 0.3
        settings.referenceDuration = 2
        settings.keyboardLowMidi = 40
        settings.keyboardHighMidi = 70
        settings.onsetIgnore = 0.2
        settings.successWindow = 0.6
        settings.successMinValid = 0.5
        settings.successGreenRatio = 0.9
        settings.autoAdvance = false
        settings.stepTimeout = 5
        settings.recordRawAudio = true
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(TrainerSettings.self, from: data) == settings)
    }

    @Test func missingKeysUseDefaults() throws {
        #expect(try decode("{}") == TrainerSettings())

        var expected = TrainerSettings()
        expected.a4 = 442
        #expect(try decode(#"{"a4": 442}"#) == expected)
    }

    @Test(arguments: [
        (#"{"a4": 300}"#, #"{"a4": 400}"#),
        (#"{"a4": 500}"#, #"{"a4": 480}"#),
        (#"{"keyboardLowMidi": 60, "keyboardHighMidi": 50}"#, #"{"keyboardLowMidi": 60, "keyboardHighMidi": 72}"#),
        (#"{"referenceVolume": 2}"#, #"{"referenceVolume": 1}"#),
        (#"{"referenceVolume": -1}"#, #"{"referenceVolume": 0}"#),
        (#"{"successMinValid": 0.9}"#, #"{"successMinValid": 0.4}"#),
    ])
    func normalize(input: String, expected: String) throws {
        var settings = try decode(input)
        settings.normalize()
        #expect(try settings == decode(expected))
    }
}
