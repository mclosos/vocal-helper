import Accelerate

/// The single place that decides whether a window holds a usable voice signal.
public struct SignalGate: Sendable, Equatable, Codable {
    /// Linear RMS, about -40 dBFS.
    public var minRMS: Float = 0.01
    public var minConfidence: Double = 0.85
    // Wider than the keyboard (C2 to B5), so that its outer keys can be sung flat or sharp
    // at any A4 from 400 to 480 Hz.
    public var minHz: Double = 55
    public var maxHz: Double = 1200

    public init() {}

    public func makeFrame(
        window: UnsafeBufferPointer<Float>,
        estimate: PitchEstimate?,
        timestamp: TimeInterval
    ) -> PitchFrame {
        var rms: Float = 0
        var peak: Float = 0
        if let base = window.baseAddress {
            vDSP_rmsqv(base, 1, &rms, vDSP_Length(window.count))
            vDSP_maxmgv(base, 1, &peak, vDSP_Length(window.count))
        }
        let isValid = if let estimate {
            rms >= minRMS && estimate.confidence >= minConfidence && (minHz...maxHz).contains(estimate.hz)
        } else {
            false
        }
        return PitchFrame(
            timestamp: timestamp,
            hz: estimate?.hz,
            confidence: estimate?.confidence ?? 0,
            rms: rms,
            // Clipping is only reported to the UI; it does not invalidate the frame.
            isClipped: peak >= 0.999,
            isValid: isValid
        )
    }
}
