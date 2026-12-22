import Foundation

public enum ScaleType: String, Sendable, Codable, CaseIterable {
    case major, naturalMinor, majorPentatonic, minorPentatonic, chromatic

    /// Semitones from the tonic.
    public var intervals: [Int] {
        switch self {
        case .major: [0, 2, 4, 5, 7, 9, 11]
        case .naturalMinor: [0, 2, 3, 5, 7, 8, 10]
        case .majorPentatonic: [0, 2, 4, 7, 9]
        case .minorPentatonic: [0, 3, 5, 7, 10]
        case .chromatic: Array(0..<12)
        }
    }
}

/// Allowed pitch classes within a range of notes. The chromatic type limits the range only.
public struct ScaleSet: Sendable, Equatable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    /// 0 for C through 11 for B.
    public var pitchClasses: Set<Int>
    public var lowMidi: Int
    public var highMidi: Int

    public init(id: UUID = UUID(), name: String, pitchClasses: Set<Int>, lowMidi: Int, highMidi: Int) {
        self.id = id
        self.name = name
        self.pitchClasses = pitchClasses
        self.lowMidi = lowMidi
        self.highMidi = highMidi
    }

    public init(id: UUID = UUID(), name: String, tonic: Int, type: ScaleType, lowMidi: Int, highMidi: Int) {
        let classes = Set(type.intervals.map { PitchMath.pitchClass(midi: tonic + $0) })
        self.init(id: id, name: name, pitchClasses: classes, lowMidi: lowMidi, highMidi: highMidi)
    }

    /// Sorted.
    public var allowedMidis: [Int] {
        guard lowMidi <= highMidi else { return [] }
        return (lowMidi...highMidi).filter { contains(midi: $0) }
    }

    public func isInRange(midi: Int) -> Bool {
        midi >= lowMidi && midi <= highMidi
    }

    /// Allowed class and within the range.
    public func contains(midi: Int) -> Bool {
        isInRange(midi: midi) && pitchClasses.contains(PitchMath.pitchClass(midi: midi))
    }

    /// The allowed note with the smallest error in cents; the lower one on a tie.
    public func nearestAllowedMidi(toHz hz: Double, a4: Double) -> Int? {
        let pitch = PitchMath.midi(fromHz: hz, a4: a4)
        // Rounding noise must not decide a tie.
        return allowedMidis.min { abs(pitch - Double($0)) < abs(pitch - Double($1)) - 1e-9 }
    }

    /// B2 to E4, with fixed identifiers so that saved sessions keep referring to the same preset.
    public static let presets: [ScaleSet] = [
        ScaleSet(
            id: UUID(uuid: (0xA3, 0x44, 0x19, 0x0E, 0x52, 0x8B, 0x4F, 0x6A, 0x8D, 0x0C, 0x7B, 0x31, 0x22, 0x9F, 0x6E, 0x01)),
            name: "E minor pentatonic", tonic: 4, type: .minorPentatonic, lowMidi: 47, highMidi: 64
        ),
        ScaleSet(
            id: UUID(uuid: (0xA3, 0x44, 0x19, 0x0E, 0x52, 0x8B, 0x4F, 0x6A, 0x8D, 0x0C, 0x7B, 0x31, 0x22, 0x9F, 0x6E, 0x02)),
            name: "E major", tonic: 4, type: .major, lowMidi: 47, highMidi: 64
        ),
        ScaleSet(
            id: UUID(uuid: (0xA3, 0x44, 0x19, 0x0E, 0x52, 0x8B, 0x4F, 0x6A, 0x8D, 0x0C, 0x7B, 0x31, 0x22, 0x9F, 0x6E, 0x03)),
            name: "Custom E", pitchClasses: [4, 6, 7, 9, 11, 0, 2], lowMidi: 47, highMidi: 64
        ),
    ]
}
