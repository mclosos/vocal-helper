import Testing
@testable import VocalCore

struct AudioInputTests {
    @Test(arguments: [(1, 4, 1), (4, 4, 0), (-1, 2, 0), (0, 0, nil)] as [(Int, Int, Int?)])
    func channelSelection(requested: Int, channelCount: Int, expected: Int?) {
        #expect(AudioInput.channelIndex(requested, channelCount: channelCount) == expected)
    }
}
