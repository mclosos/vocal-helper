import Foundation
import Testing
@testable import VocalCore

struct ThresholdsTests {
    @Test(arguments: [
        (15, .green), (-35, .yellow), (60, .red), (20, .green), (20.01, .yellow),
        (50, .yellow), (-50.01, .red), (nil, .noSignal), (200, .red),
    ] as [(Double?, Accuracy)])
    func defaults(cents: Double?, expected: Accuracy) {
        #expect(Thresholds().classify(cents: cents) == expected)
    }

    @Test(arguments: [(15, .yellow), (-35, .red)] as [(Double, Accuracy)])
    func stricterThresholdsRegrade(cents: Double, expected: Accuracy) {
        #expect(Thresholds(green: 10, red: 30).classify(cents: cents) == expected)
    }

    @Test func redNeverDropsBelowGreen() {
        #expect(Thresholds(green: 40, red: 30).red == 40)

        var thresholds = Thresholds()
        thresholds.setGreen(60)
        #expect(thresholds.red == 60)

        thresholds = Thresholds()
        thresholds.setRed(5)
        #expect(thresholds.red == 20)
    }

    @Test func codableRoundTrip() throws {
        let thresholds = Thresholds(green: 12, red: 34)
        let data = try JSONEncoder().encode(thresholds)
        #expect(try JSONDecoder().decode(Thresholds.self, from: data) == thresholds)
    }
}
