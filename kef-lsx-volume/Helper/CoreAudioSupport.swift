import CoreAudio
import Foundation

// MARK: - CoreAudio helpers

func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ el: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: el)
}

func getProp<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ def: T) -> T? {
    var a = a
    var v = def
    var size = UInt32(MemoryLayout<T>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
    return v
}

func setProp<T>(_ id: AudioObjectID, _ a: AudioObjectPropertyAddress, _ value: T) -> OSStatus {
    var a = a
    var v = value
    return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v)
}

func getString(_ id: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
    var a = addr(sel)
    var v: Unmanaged<CFString>? = nil
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return "" }
    return v?.takeRetainedValue() as String? ?? ""
}

func allDevices() -> [AudioObjectID] {
    var a = addr(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
    let n = Int(size) / MemoryLayout<AudioObjectID>.size
    var ids = [AudioObjectID](repeating: 0, count: n)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

func findProxy(in devices: [AudioObjectID] = allDevices()) -> AudioObjectID? {
    devices.first { getString($0, kAudioDevicePropertyDeviceUID) == proxyUID }
}
func findInput() -> AudioObjectID? {
    guard let prefix = Config.restoreInputUIDPrefix else { return nil }
    return allDevices().first { getString($0, kAudioDevicePropertyDeviceUID).hasPrefix(prefix) }
}
func findReal(in devices: [AudioObjectID] = allDevices()) -> AudioObjectID? {
    devices.first { getString($0, kAudioDevicePropertyModelUID).contains(realModelMatch) }
}

func findBuiltInSpeakers(in devices: [AudioObjectID]) -> AudioObjectID? {
    let output = kAudioObjectPropertyScopeOutput
    return devices.first { device in
        guard getProp(device, addr(kAudioDevicePropertyTransportType), UInt32(0)) == kAudioDeviceTransportTypeBuiltIn,
              getProp(device, addr(kAudioDevicePropertyDeviceCanBeDefaultDevice, output), UInt32(0)) == 1 else { return false }
        // The headphone jack can also be a built-in output. Check the speaker UID or
        // the internal speaker data source ('ispk') on Macs with a shared output.
        return getString(device, kAudioDevicePropertyDeviceUID) == "BuiltInSpeakerDevice" ||
            getProp(device, addr(kAudioDevicePropertyDataSource, output), UInt32(0)) == 0x6973706B
    }
}
