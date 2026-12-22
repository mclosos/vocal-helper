/// A device with at least one input channel.
public struct InputDevice: Sendable, Equatable, Codable, Identifiable {
    /// Stays the same across reconnections and restarts, unlike the CoreAudio object id.
    public var uid: String
    public var name: String
    public var channelCount: Int

    public var id: String { uid }

    public init(uid: String, name: String, channelCount: Int) {
        self.uid = uid
        self.name = name
        self.channelCount = channelCount
    }
}
