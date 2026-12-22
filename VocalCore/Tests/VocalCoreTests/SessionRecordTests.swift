import Foundation
import Testing
@testable import VocalCore

struct SessionRecordTests {
    @Test func codableRoundTrip() throws {
        let record = Synthetic.record(cents: [5, nil, -30])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(SessionRecord.self, from: encoder.encode(record)) == record)
    }
}
