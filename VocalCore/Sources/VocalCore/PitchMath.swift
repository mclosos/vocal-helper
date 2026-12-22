import Foundation

/// MIDI, Hz and cents conversions. MIDI numbers are fractional where a pitch is measured.
public enum PitchMath {
    private static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    public static func midi(fromHz hz: Double, a4: Double = 440) -> Double {
        precondition(hz > 0 && a4 > 0, "Callers must filter out non-positive frequencies")
        return 69 + 12 * log2(hz / a4)
    }

    public static func hz(fromMidi midi: Double, a4: Double = 440) -> Double {
        a4 * pow(2, (midi - 69) / 12)
    }

    /// Positive when `hz` is above the target. Octaves are not folded.
    public static func cents(_ hz: Double, relativeTo targetHz: Double) -> Double {
        precondition(hz > 0 && targetHz > 0, "Callers must filter out non-positive frequencies")
        return 1200 * log2(hz / targetHz)
    }

    public static func nearestMidi(toHz hz: Double, a4: Double = 440) -> Int {
        Int(midi(fromHz: hz, a4: a4).rounded())
    }

    /// Scientific pitch notation with sharps: 60 is "C4".
    public static func noteName(midi: Int) -> String {
        let pitchClass = pitchClass(midi: midi)
        let octave = (midi - pitchClass) / 12 - 1
        return "\(noteNames[pitchClass])\(octave)"
    }

    /// 0 for C through 11 for B.
    public static func pitchClass(midi: Int) -> Int {
        ((midi % 12) + 12) % 12
    }
}
