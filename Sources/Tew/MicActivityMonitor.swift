import CoreAudio
import Foundation

/// Monitors whether any system audio input device (microphone) is actively running,
/// using CoreAudio property listeners without opening any audio input stream.
@MainActor
final class MicActivityMonitor: ObservableObject {
    @Published private(set) var isMicrophoneInUse: Bool = false

    private var monitoredDeviceIDs: [AudioDeviceID] = []
    private var listenerQueue = DispatchQueue(label: "com.tew.micmonitor", qos: .utility)
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var deviceRunningListenerBlock: AudioObjectPropertyListenerBlock?

    init() {
        setupListeners()
        refresh()
    }

    func shutdown() {
        removeDeviceRunningListeners()
        if let block = devicesListenerBlock {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &addr,
                listenerQueue,
                block
            )
            devicesListenerBlock = nil
        }
    }

    func refresh() {
        let devices = fetchInputDevices()
        var running = false
        for deviceID in devices {
            if isDeviceRunning(deviceID) {
                running = true
                break
            }
        }
        if isMicrophoneInUse != running {
            isMicrophoneInUse = running
        }
    }

    private func setupListeners() {
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.rebindDeviceListeners()
                self?.refresh()
            }
        }
        devicesListenerBlock = devicesBlock

        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            listenerQueue,
            devicesBlock
        )

        deviceRunningListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }

        rebindDeviceListeners()
    }

    private func rebindDeviceListeners() {
        removeDeviceRunningListeners()
        guard let block = deviceRunningListenerBlock else { return }

        let inputDevices = fetchInputDevices()
        monitoredDeviceIDs = inputDevices
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for deviceID in inputDevices {
            AudioObjectAddPropertyListenerBlock(deviceID, &addr, listenerQueue, block)
        }
    }

    private func removeDeviceRunningListeners() {
        guard let block = deviceRunningListenerBlock else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        for deviceID in monitoredDeviceIDs {
            AudioObjectRemovePropertyListenerBlock(deviceID, &addr, listenerQueue, block)
        }
        monitoredDeviceIDs.removeAll()
    }

    private func fetchInputDevices() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var devices = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(sys, &addr, 0, nil, &size, &devices) == noErr else {
            return []
        }
        return devices.filter { hasInputStreams($0) }
    }

    private func hasInputStreams(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size)
        return status == noErr && size > 0
    }

    private func isDeviceRunning(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &running)
        return status == noErr && running != 0
    }
}
