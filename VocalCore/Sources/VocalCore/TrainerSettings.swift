import Foundation

/// Every adjustable parameter. Sessions are only comparable with equal settings.
public struct TrainerSettings: Sendable, Equatable, Codable {
    public var a4: Double = 440
    public var thresholds = Thresholds()
    public var gate = SignalGate()
    /// `nil` follows the system input.
    public var inputDevice: InputDevice?
    public var inputChannel = 0
    /// 0...1.
    public var referenceVolume: Float = 0.7
    public var referenceDuration: TimeInterval = 1.0
    public var keyboardLowMidi = 47   // B2
    public var keyboardHighMidi = 64  // E4
    public var onsetIgnore: TimeInterval = 0.1
    public var successWindow: TimeInterval = 0.4
    public var successMinValid: TimeInterval = 0.3
    public var successGreenRatio = 0.8
    public var autoAdvance = true
    /// `nil` means no timeout.
    public var stepTimeout: TimeInterval?
    public var recordRawAudio = false

    public init() {}

    /// Keys missing from older saves keep their defaults.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func decode<T: Decodable>(_ key: CodingKeys, into value: inout T) throws {
            value = try values.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try decode(.a4, into: &a4)
        try decode(.thresholds, into: &thresholds)
        try decode(.gate, into: &gate)
        inputDevice = try values.decodeIfPresent(InputDevice.self, forKey: .inputDevice)
        try decode(.inputChannel, into: &inputChannel)
        try decode(.referenceVolume, into: &referenceVolume)
        try decode(.referenceDuration, into: &referenceDuration)
        try decode(.keyboardLowMidi, into: &keyboardLowMidi)
        try decode(.keyboardHighMidi, into: &keyboardHighMidi)
        try decode(.onsetIgnore, into: &onsetIgnore)
        try decode(.successWindow, into: &successWindow)
        try decode(.successMinValid, into: &successMinValid)
        try decode(.successGreenRatio, into: &successGreenRatio)
        try decode(.autoAdvance, into: &autoAdvance)
        stepTimeout = try values.decodeIfPresent(TimeInterval.self, forKey: .stepTimeout)
        try decode(.recordRawAudio, into: &recordRawAudio)
    }

    /// The closest note within the keyboard range.
    public func clampedToKeyboard(_ midi: Int) -> Int {
        max(keyboardLowMidi, min(keyboardHighMidi, midi))
    }

    /// Brings out-of-range values back into range.
    public mutating func normalize() {
        a4 = min(480, max(400, a4))
        // At least one octave of keys.
        keyboardHighMidi = max(keyboardHighMidi, keyboardLowMidi + 12)
        referenceVolume = min(1, max(0, referenceVolume))
        successMinValid = min(successMinValid, successWindow)
    }
}
