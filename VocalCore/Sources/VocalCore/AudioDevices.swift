#if os(macOS)
import CoreAudio

/// The few CoreAudio queries needed to list input devices and notice that one has gone away.
enum AudioDevices {
    static func defaultInputID() -> AudioObjectID? {
        var address = globalAddress(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    static func allIDs() -> [AudioObjectID] {
        var address = globalAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = ids.withUnsafeMutableBytes { buffer in
            buffer.baseAddress.map { AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0) }
        }
        return status == noErr ? Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size)) : []
    }

    static func name(of id: AudioObjectID) -> String? {
        string(kAudioObjectPropertyName, of: id)
    }

    static func inputDevices() -> [InputDevice] {
        allIDs().compactMap(inputDevice)
    }

    /// `nil` for output-only and hidden devices.
    static func inputDevice(_ id: AudioObjectID) -> InputDevice? {
        let channelCount = inputChannelCount(of: id)
        guard channelCount > 0, !isHidden(id),
              let uid = string(kAudioDevicePropertyDeviceUID, of: id),
              // AVAudioEngine's own temporary device.
              !uid.hasPrefix("CADefaultDeviceAggregate")
        else { return nil }
        return InputDevice(uid: uid, name: name(of: id) ?? "Input device", channelCount: channelCount)
    }

    static func id(forUID uid: String) -> AudioObjectID? {
        allIDs().first { string(kAudioDevicePropertyDeviceUID, of: $0) == uid }
    }

    /// Calls `onChange` on the main queue whenever a device appears or disappears,
    /// or the system picks another default input.
    /// There is no removal: the observer lives as long as the app.
    static func observeDevices(_ onChange: @escaping @Sendable () -> Void) {
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice] {
            var address = globalAddress(selector)
            AudioObjectAddPropertyListenerBlock(system, &address, .main) { _, _ in onChange() }
        }
    }

    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> String? {
        var address = globalAddress(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    private static func isHidden(_ id: AudioObjectID) -> Bool {
        var address = globalAddress(kAudioDevicePropertyIsHidden)
        var hidden: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &hidden)
        return status == noErr && hidden != 0
    }

    private static func inputChannelCount(of id: AudioObjectID) -> Int {
        var address = globalAddress(kAudioDevicePropertyStreamConfiguration)
        address.mScope = kAudioObjectPropertyScopeInput
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
        // A variable-length list: one entry per stream.
        let memory = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { memory.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, memory) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static var system: AudioObjectID { AudioObjectID(kAudioObjectSystemObject) }

    private static func globalAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}
#endif
