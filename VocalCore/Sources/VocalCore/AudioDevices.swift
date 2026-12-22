#if os(macOS)
import CoreAudio

/// The few CoreAudio queries needed to notice that the input device in use has gone away.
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
        var address = globalAddress(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0)
        }
        return status == noErr ? name?.takeRetainedValue() as String? : nil
    }

    /// Calls `onChange` on the main queue whenever a device appears or disappears.
    /// There is no removal: the observer lives as long as the app.
    static func observeDeviceList(_ onChange: @escaping @Sendable () -> Void) {
        var address = globalAddress(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(system, &address, .main) { _, _ in onChange() }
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
