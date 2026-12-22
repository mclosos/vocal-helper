public enum Accuracy: String, Sendable, Codable, CaseIterable {
    case green, yellow, red, noSignal
}

/// Accuracy limits in cents. Results store cents and are classified on read,
/// so changing the thresholds re-grades them.
public struct Thresholds: Sendable, Equatable, Codable {
    /// Inclusive.
    public private(set) var green: Double
    /// Inclusive upper bound of yellow; never below `green`.
    public private(set) var red: Double

    public init(green: Double = 20, red: Double = 50) {
        self.green = max(0, green)
        self.red = max(self.green, red)
    }

    /// Decoding goes through `init`, so that stored values are clamped too.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            green: try values.decode(Double.self, forKey: .green),
            red: try values.decode(Double.self, forKey: .red)
        )
    }

    public mutating func setGreen(_ value: Double) {
        self = Thresholds(green: value, red: red)
    }

    public mutating func setRed(_ value: Double) {
        self = Thresholds(green: green, red: value)
    }

    public func classify(cents: Double?) -> Accuracy {
        guard let cents else { return .noSignal }
        return switch abs(cents) {
        case ...green: .green
        case ...red: .yellow
        default: .red
        }
    }
}
