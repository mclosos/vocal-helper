import Testing
@testable import VocalCore

struct PitchMathTests {
    @Test func a4IsMidi69() {
        #expect(PitchMath.midi(fromHz: 440) == 69)
        #expect(PitchMath.noteName(midi: PitchMath.nearestMidi(toHz: 440)) == "A4")
        #expect(PitchMath.cents(440, relativeTo: PitchMath.hz(fromMidi: 69)) == 0)
    }

    @Test func slightlySharpA4() {
        #expect(abs(PitchMath.cents(442, relativeTo: 440) - 7.85) < 0.01)
    }

    /// Target is A3 (MIDI 57): the error keeps the octave.
    @Test(arguments: [(59, 200.0), (69, 1200.0), (55, -200.0)])
    func centsAgainstA3(sung: Int, expected: Double) {
        let cents = PitchMath.cents(
            PitchMath.hz(fromMidi: Double(sung)),
            relativeTo: PitchMath.hz(fromMidi: 57)
        )
        #expect(abs(cents - expected) < 1e-9)
    }

    @Test(arguments: 36...96)
    func midiRoundTrip(midi: Int) {
        let hz = PitchMath.hz(fromMidi: Double(midi))
        #expect(abs(PitchMath.midi(fromHz: hz) - Double(midi)) < 1e-9)
    }

    @Test func customA4() {
        #expect(PitchMath.hz(fromMidi: 69, a4: 442) == 442)
    }

    @Test(arguments: [
        (47, "B2"), (57, "A3"), (59, "B3"), (60, "C4"),
        (61, "C#4"), (64, "E4"), (69, "A4"), (21, "A0"),
    ])
    func noteNames(midi: Int, name: String) {
        #expect(PitchMath.noteName(midi: midi) == name)
    }

    @Test(arguments: [(60, 0), (59, 11), (-1, 11)])
    func pitchClasses(midi: Int, expected: Int) {
        #expect(PitchMath.pitchClass(midi: midi) == expected)
    }
}
