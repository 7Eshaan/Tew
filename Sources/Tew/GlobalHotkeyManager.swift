import Carbon
import Foundation

/// Registers system-wide Carbon HIToolbox shortcuts:
/// - Control + Option + M: Toggle typing sounds mute
/// - Control + Option + T: Open Tew Settings / Popover fallback (useful if menu bar is crowded)
@MainActor
final class GlobalHotkeyManager {
    private var muteHotKeyRef: EventHotKeyRef?
    private var openHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    var onMuteToggle: (() -> Void)?
    var onOpenTew: (() -> Void)?

    init() {
        registerShortcuts()
    }

    func shutdown() {
        if let hk = muteHotKeyRef {
            UnregisterEventHotKey(hk)
            muteHotKeyRef = nil
        }
        if let hk = openHotKeyRef {
            UnregisterEventHotKey(hk)
            openHotKeyRef = nil
        }
        if let eh = eventHandlerRef {
            RemoveEventHandler(eh)
            eventHandlerRef = nil
        }
    }

    private func registerShortcuts() {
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

        let modifiers = UInt32(controlKey | optionKey)

        // Control + Option + M (keyCode 46)
        var muteRef: EventHotKeyRef?
        if RegisterEventHotKey(46, modifiers, EventHotKeyID(signature: 0x5445574D, id: 1), GetApplicationEventTarget(), 0, &muteRef) == noErr {
            muteHotKeyRef = muteRef
        }

        // Control + Option + T (keyCode 17)
        var openRef: EventHotKeyRef?
        if RegisterEventHotKey(17, modifiers, EventHotKeyID(signature: 0x54455754, id: 2), GetApplicationEventTarget(), 0, &openRef) == noErr {
            openHotKeyRef = openRef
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
        guard status == noErr else {
            return OSStatus(eventNotHandledErr)
        }
        let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
        let id = hotKeyID.id
        Task { @MainActor in
            if id == 1 {
                manager.onMuteToggle?()
            } else if id == 2 {
                manager.onOpenTew?()
            }
        }
        return noErr
    }
}
