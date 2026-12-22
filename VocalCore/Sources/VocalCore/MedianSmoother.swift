/// Median of the last few values, for the tuner pointer only: scoring and export use raw frames.
public struct MedianSmoother: Sendable {
    private let size: Int
    private var history: [Double?] = []

    public init(size: Int = 5) {
        precondition(size > 0, "Size must be positive")
        self.size = size
    }

    /// `nil` means no signal. Returns `nil` unless most of the window has a value,
    /// so that the pointer goes dark instead of sticking when the signal is lost.
    public mutating func add(_ value: Double?) -> Double? {
        history.append(value)
        if history.count > size {
            history.removeFirst()
        }
        let values = history.compactMap { $0 }.sorted()
        guard values.count >= size / 2 + 1 else { return nil }
        let middle = values.count / 2
        return values.count.isMultiple(of: 2) ? (values[middle - 1] + values[middle]) / 2 : values[middle]
    }

    public mutating func reset() {
        history.removeAll(keepingCapacity: true)
    }
}
