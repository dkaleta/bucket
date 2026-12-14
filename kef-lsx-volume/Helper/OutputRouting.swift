import CoreAudio

/// Device-list and default-output notifications can arrive in either order. Decide
/// from the current pair of devices, including when only the USB list changed.
struct OutputRouting {
    enum Action: Equatable {
        case keep
        case waitForUSB
        case select(AudioObjectID)
    }

    private var restoreProxyOnReturn = false

    mutating func update(enabled: Bool, current: AudioObjectID, proxy: AudioObjectID?,
                         usb: AudioObjectID?, speakers: AudioObjectID?, confirmedDisconnect: Bool) -> Action {
        guard enabled else {
            restoreProxyOnReturn = false
            return .keep
        }
        guard current != kAudioObjectUnknown else { return .keep }

        if usb == nil {
            // macOS may already have picked the speakers, or left the virtual KEF selected.
            restoreProxyOnReturn = current == proxy || current == speakers
            guard current == proxy, let speakers else { return .keep }
            return confirmedDisconnect ? .select(speakers) : .waitForUSB
        }

        guard let proxy else { return .keep }
        let restore = restoreProxyOnReturn && current == speakers
        restoreProxyOnReturn = false
        return current == usb || restore ? .select(proxy) : .keep
    }
}
