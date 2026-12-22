import Foundation

/// The reference tone, synthesized with a soft attack and release so that it does not click.
public enum ToneSynth {
    /// Weak upper harmonics make the tone easier to hear on headphones while F0 stays unambiguous.
    private static let harmonics: [Double] = [1, 0.3, 0.15]

    public static func render(
        hz: Double,
        duration: TimeInterval,
        sampleRate: Double,
        amplitude: Float = 0.5,
        attack: TimeInterval = 0.02,
        release: TimeInterval = 0.08
    ) -> [Float] {
        let count = Int(duration * sampleRate)
        let attackCount = max(1, attack * sampleRate)
        let releaseCount = max(1, release * sampleRate)
        // Dividing by the sum of the harmonic amplitudes keeps the peak within `amplitude`.
        let scale = Double(amplitude) / harmonics.reduce(0, +)

        return (0..<count).map { index in
            let phase = 2 * Double.pi * hz * Double(index) / sampleRate
            var value = 0.0
            for (offset, level) in harmonics.enumerated() {
                value += level * sin(Double(offset + 1) * phase)
            }
            // Raised cosine; zero on both the first and the last sample.
            let rise = min(1, Double(index) / attackCount)
            let fall = min(1, Double(count - 1 - index) / releaseCount)
            let envelope = 0.25 * (1 - cos(.pi * rise)) * (1 - cos(.pi * fall))
            return Float(scale * envelope * value)
        }
    }
}
