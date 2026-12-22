import Testing
@testable import VocalCore

struct SavedNamesTests {
    @Test func newSequencesTakeTheLowestFreeNumber() {
        let saved = [NoteSequence(name: "Sequence 1"), NoteSequence(name: "Sequence 3")]
        #expect(NoteSequence.untitled(besides: saved).name == "Sequence 2")
    }

    @Test func editingAPresetMakesACopy() {
        let preset = NoteSequence.presets[0]
        let copy = preset.detachedFromPreset()
        #expect(copy.id != preset.id)
        #expect(copy.name == "Chorus anchors (edited)")
        #expect(copy.detachedFromPreset() == copy)
    }

    @Test func customSetsAreNumberedAndKeepTheirNumber() {
        var edited = ScaleSet.presets[0]
        edited.name = ScaleSet.customName
        let first = edited.asOwn(besides: [])
        #expect(first.id != edited.id)
        #expect(first.name == "Custom 1")

        var second = edited.asOwn(besides: [first])
        #expect(second.name == "Custom 2")
        second.name = ScaleSet.customName
        #expect(second.asOwn(besides: [first, ScaleSet(id: second.id, name: "Custom 2", pitchClasses: [0], lowMidi: 47, highMidi: 64)]).name == "Custom 2")
    }

    @Test func aRangeChangeOfAPresetIsMarkedAsEdited() {
        var edited = ScaleSet.presets[1]
        edited.highMidi = 70
        #expect(edited.asOwn(besides: []).name == "E major (edited)")
    }
}
