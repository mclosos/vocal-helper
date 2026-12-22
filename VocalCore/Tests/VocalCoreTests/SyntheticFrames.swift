import Foundation
@testable import VocalCore

/// Pitch frames made without audio.
enum Synthetic {
    static let frameDuration = 512.0 / 48000
    /// A3.
    static let target = 57

    /// A valid frame `cents` away from the target, or "no signal" when `cents` is `nil`.
    static func frame(cents: Double?, timestamp: TimeInterval = 0) -> PitchFrame {
        let hz = cents.map { PitchMath.hz(fromMidi: Double(target) + $0 / 100) }
        return PitchFrame(
            timestamp: timestamp,
            hz: hz,
            confidence: hz == nil ? 0 : 1,
            rms: hz == nil ? 0 : 0.2,
            isClipped: false,
            isValid: hz != nil
        )
    }

    static func scored(cents: Double?, counted: Bool = true) -> ScoredFrame {
        ScoredFrame(frame: frame(cents: cents), targetMidi: target, cents: cents, counted: counted)
    }

    /// Frames one hop apart for `duration` seconds; `cents` is asked for each frame index.
    static func frames(
        _ duration: TimeInterval,
        from start: TimeInterval = 0,
        cents: (Int) -> Double?
    ) -> [PitchFrame] {
        (0..<Int((duration / frameDuration).rounded())).map {
            frame(cents: cents($0), timestamp: start + Double($0) * frameDuration)
        }
    }
}
