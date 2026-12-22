import Testing
@testable import VocalCore

struct ScaleSetTests {
    private let pentatonic = ScaleSet.presets[0]

    private func nearest(_ scale: ScaleSet, midi: Double) -> Int? {
        scale.nearestAllowedMidi(toHz: PitchMath.hz(fromMidi: midi), a4: 440)
    }

    @Test(arguments: [
        ("E minor pentatonic", [4, 7, 9, 11, 2]),
        ("E major", [4, 6, 8, 9, 11, 1, 3]),
        ("Custom E", [4, 6, 7, 9, 11, 0, 2]),
    ])
    func presetClasses(name: String, classes: [Int]) throws {
        let scale = try #require(ScaleSet.presets.first { $0.name == name })
        #expect(scale.pitchClasses == Set(classes))
    }

    /// F3 is out of the set, G3 is in, E5 is above the range.
    @Test(arguments: [(53, false), (55, true), (76, false)])
    func contains(midi: Int, expected: Bool) {
        #expect(pentatonic.contains(midi: midi) == expected)
    }

    @Test(arguments: [
        (53.1, 52),  // F3 + 10 cents: E3 is closer than G3
        (53.5, 52),  // exactly halfway: the lower note
        (36.0, 47),  // below the range: its bottom note
    ])
    func nearestAllowed(sung: Double, expected: Int) {
        #expect(nearest(pentatonic, midi: sung) == expected)
    }

    @Test func chromaticLimitsTheRangeOnly() {
        let scale = ScaleSet(name: "Range", tonic: 0, type: .chromatic, lowMidi: 47, highMidi: 64)
        #expect((47...64).allSatisfy { nearest(scale, midi: Double($0)) == $0 })
    }
}
