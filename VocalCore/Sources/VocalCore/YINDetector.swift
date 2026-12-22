import Accelerate

public struct PitchEstimate: Sendable, Equatable {
    public var hz: Double
    /// 1 - d'(tau) at the chosen period, in 0...1.
    public var confidence: Double

    public init(hz: Double, confidence: Double) {
        self.hz = hz
        self.confidence = confidence
    }
}

/// Monophonic F0 estimation (YIN, de Cheveigné & Kawahara 2002, steps 2–5).
///
/// Not `Sendable`: the scratch buffer is owned by a single analysis worker.
public final class YINDetector {
    private let windowSize: Int
    private let minHz: Double
    private let maxHz: Double
    private let threshold: Double
    /// d'(tau), preallocated so that `estimate` never allocates.
    private var normalized: [Double]

    public init(windowSize: Int, minHz: Double = 65, maxHz: Double = 1000, threshold: Double = 0.15) {
        precondition(windowSize > 0 && minHz > 0 && maxHz > minHz, "Invalid detector configuration")
        self.windowSize = windowSize
        self.minHz = minHz
        self.maxHz = maxHz
        self.threshold = threshold
        normalized = Array(repeating: 1, count: windowSize / 2 + 1)
    }

    /// Returns `nil` for silence.
    public func estimate(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> PitchEstimate? {
        let tauMin = max(1, Int((sampleRate / maxHz).rounded(.down)))
        let tauMax = Int((sampleRate / minHz).rounded(.up))
        precondition(
            samples.count <= windowSize && samples.count >= 2 * tauMax,
            "Window size does not fit the sample rate and minimum frequency"
        )
        guard let base = samples.baseAddress else { return nil }

        let length = vDSP_Length(samples.count - tauMax)
        var energy: Float = 0
        vDSP_svesq(base, 1, &energy, length)
        guard energy >= 1e-10 else { return nil }

        // Difference function via d(tau) = e(0) + e(tau) - 2 r(tau), then cumulative mean normalization.
        var sum = 0.0
        normalized[0] = 1
        for tau in 1...tauMax {
            var shiftedEnergy: Float = 0
            var correlation: Float = 0
            vDSP_svesq(base + tau, 1, &shiftedEnergy, length)
            vDSP_dotpr(base, 1, base + tau, 1, &correlation, length)
            let difference = max(0, Double(energy) + Double(shiftedEnergy) - 2 * Double(correlation))
            sum += difference
            normalized[tau] = sum > 0 ? difference * Double(tau) / sum : 1
        }

        let tau = period(in: tauMin...tauMax)
        let confidence = min(1, max(0, 1 - normalized[tau]))
        return PitchEstimate(hz: sampleRate / interpolated(tau, tauMax: tauMax), confidence: confidence)
    }

    /// The first dip below the threshold, falling back to the global minimum (which then has low confidence).
    private func period(in range: ClosedRange<Int>) -> Int {
        var best = range.lowerBound
        for var tau in range {
            if normalized[tau] < threshold {
                while tau < range.upperBound && normalized[tau + 1] < normalized[tau] {
                    tau += 1
                }
                return tau
            }
            if normalized[tau] < normalized[best] {
                best = tau
            }
        }
        return best
    }

    /// Parabolic interpolation around `tau` for sub-sample precision.
    private func interpolated(_ tau: Int, tauMax: Int) -> Double {
        guard tau > 1, tau < tauMax else { return Double(tau) }
        let left = normalized[tau - 1], mid = normalized[tau], right = normalized[tau + 1]
        let curvature = left - 2 * mid + right
        guard curvature > 0 else { return Double(tau) }
        return Double(tau) + 0.5 * (left - right) / curvature
    }
}
