import Foundation

/// One analyzed window of the input signal.
public struct PitchFrame: Sendable, Equatable, Codable {
    /// Seconds since input start, derived from the sample position (not wall clock).
    public var timestamp: TimeInterval
    /// `nil` when the detector returned nothing.
    public var hz: Double?
    public var confidence: Double
    /// Linear, 0...1.
    public var rms: Float
    public var isClipped: Bool
    /// Decided by `SignalGate`. An invalid frame is "no signal", never a hit or a miss.
    public var isValid: Bool

    public init(timestamp: TimeInterval, hz: Double?, confidence: Double, rms: Float, isClipped: Bool, isValid: Bool) {
        self.timestamp = timestamp
        self.hz = hz
        self.confidence = confidence
        self.rms = rms
        self.isClipped = isClipped
        self.isValid = isValid
    }
}
