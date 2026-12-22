import Testing
@testable import VocalCore

struct MedianSmootherTests {
    /// The output after each input, for the default window of 5.
    @Test(arguments: [
        // An outlier is suppressed.
        ([10, 12, 100, 11, 13], [nil, nil, 12, 11.5, 12]),
        // Too few values among the gaps.
        ([10, nil, 12, nil, nil], [nil, nil, nil, nil, nil]),
        // The pointer goes dark once the signal is mostly gone.
        ([1, 2, 3, nil, nil, nil], [nil, nil, 2, 2, 2, nil]),
    ] as [([Double?], [Double?])])
    func smoothing(input: [Double?], expected: [Double?]) {
        var smoother = MedianSmoother()
        #expect(input.map { smoother.add($0) } == expected)
    }

    @Test func resetClearsHistory() {
        var smoother = MedianSmoother()
        for value in [1.0, 2, 3] {
            _ = smoother.add(value)
        }
        smoother.reset()
        #expect(smoother.add(4) == nil)
    }
}
