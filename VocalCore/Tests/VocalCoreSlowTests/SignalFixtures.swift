import Foundation

enum Waveform: CaseIterable {
    case sine, harmonic

    /// `amplitudes[0]` is the fundamental.
    var amplitudes: [Double] {
        switch self {
        case .sine: [1]
        case .harmonic: [1, 0.6, 0.4]
        }
    }
}

func signal(_ hz: Double, sampleRate: Double, seconds: Double, waveform: Waveform) -> [Float] {
    (0..<Int(seconds * sampleRate)).map { index in
        let phase = 2 * Double.pi * hz * Double(index) / sampleRate
        let value = waveform.amplitudes.enumerated().reduce(0) { $0 + $1.element * sin(Double($1.offset + 1) * phase) }
        return Float(0.4 * value)
    }
}
