import SwiftUI
import VocalCore

extension Accuracy {
    var color: Color {
        switch self {
        case .green: .green
        case .yellow: .yellow
        case .red: .red
        case .noSignal: .gray
        }
    }

    /// Shown with the color, which must never be the only carrier of the result.
    var symbol: String {
        switch self {
        case .green: "✓"
        case .yellow: "~"
        case .red: "✗"
        case .noSignal: "–"
        }
    }
}
