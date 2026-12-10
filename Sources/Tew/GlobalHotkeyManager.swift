import Carbon
import Foundation

/// Registers a system-wide mute shortcut (Control + Option + M) via Carbon HIToolbox.
/// Works without requiring Accessibility or Input Monitoring permissions.
@MainActor
final class GlobalHotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onMuteToggle: (() -> Void)?

    init() {
        registerMuteShortcut()
    }

    func shutdown() {
        if let hk = hotKeyRef {
            UnregisterEventHotKey(hk)
            hotKeyRef = nil
        }
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }

    private func registerMuteShortcut() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()

        var handlerRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            GlobalHotkeyManager.hotKeyCallback,
            1,
            &eventType,
            userData,
            &handlerRef
        )
        guard status == noErr else { return }
        eventHandlerRef = handlerRef

        let hotKeyID = EventHotKeyID(signature: 0x5445574D, id: 1) // 'TEWM'
        // Virtual keyCode 46 = 'M'; Control + Option
        let modifiers = UInt32(controlKey | optionKey)
        var hkRef: EventHotKeyRef?
        if RegisterEventHotKey(46, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hkRef) == noErr {
            hotKeyRef = hkRef
        }
    }

    private nonisolated static let hotKeyCallback: EventHandlerUPP = { _, event, userData in
        guard let userData, let event else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr, hotKeyID.id == 1 else {
            return OSStatus(eventNotHandledErr)
        }
        let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor in
            manager.onMuteToggle?()
        }
        return noErr
    }
}
