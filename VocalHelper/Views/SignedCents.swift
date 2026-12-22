import Foundation

extension Double {
    /// "+12 ¢", "−35 ¢", "0 ¢".
    var signedCents: String {
        let style = FloatingPointFormatStyle<Double>.number
            .precision(.fractionLength(0))
            .sign(strategy: .always(includingZero: false))
        return "\(formatted(style)) ¢"
    }
}
