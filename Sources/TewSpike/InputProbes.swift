import AppKit
import CoreGraphics
import Foundation

enum KeyCategory: String, Sendable {
    case leftHand = "left"
    case rightHand = "right"
    case delete = "delete"
    case shortcut = "shortcut"
}

enum InputPermissionState: String, Sendable {
    case notDetermined = "Not Granted (Prompt Available or Unasked)"
    case promptDidNotAppear = "Prompt Suppressed / Previously Denied (Needs System Settings)"
    case deniedByUser = "Denied at System Prompt"
    case grantedNeedsRelaunch = "Granted in Settings? Relaunch Required if Tap Fails"
    case active = "Active (Listen-Only CGEventTap Running)"
    case revokedWhileRunning = "Revoked While Running (Fell Back to Counter)"
    case tapTimedOutReenabled = "Tap Timed Out & Auto-Reenabled"
}

struct ReducedKeySample: Sendable {
    let timestamp: ContinuousClock.Instant
    let category: KeyCategory
}

@MainActor
final class InputProbeController: ObservableObject {
    // Spike 2: Permission-free counter
    @Published private(set) var counterKeyDownInitial: UInt32 = 0
    @Published private(set) var counterKeyDownCurrent: UInt32 = 0
    @Published private(set) var counterKeyDownDelta: UInt32 = 0
    @Published private(set) var counterFlagsChangedDelta: UInt32 = 0
    @Published private(set) var secondsSinceLastKeyDown: TimeInterval = 0
    @Published private(set) var globalMonitorFiredWithoutPermission: Bool = false
    @Published private(set) var isCounterPolling: Bool = false

    // Spike 3: Full CGEventTap + TCC lifecycle
    @Published private(set) var preflightGranted: Bool = false
    @Published private(set) var permissionState: InputPermissionState = .notDetermined
    @Published private(set) var tapEventCount: Int = 0
    @Published private(set) var lastCategory: String = "—"
    @Published private(set) var tapDisableTimeoutCount: Int = 0
    @Published private(set) var tapDisableRevokeCount: Int = 0
    @Published private(set) var lastDiagnosticNote: String = "Ready"

    private var counterTimer: Timer?
    private var globalMonitorToken: Any?
    private var initialFlagsChanged: UInt32 = 0

    // Tap state owned by MainActor
    private var runLoopSource: CFRunLoopSource?
    private var tapPort: CFMachPort?
    private var activeObserver: NSObjectProtocol?

    init() {
        counterKeyDownInitial = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        counterKeyDownCurrent = counterKeyDownInitial
        initialFlagsChanged = CGEventSource.counterForEventType(.combinedSessionState, eventType: .flagsChanged)
        refreshPreflight()

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleAppBecameActive()
            }
        }
    }

    func shutdown() {
        stopCounterProbe()
        teardownEventTap()
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
            activeObserver = nil
        }
    }

    // MARK: - Spike 2: Permission-Free Probes

    func startCounterProbe() {
        stopCounterProbe()
        isCounterPolling = true
        counterKeyDownInitial = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        initialFlagsChanged = CGEventSource.counterForEventType(.combinedSessionState, eventType: .flagsChanged)
        pollCounterOnce()

        // Also test whether NSEvent.addGlobalMonitorForEvents fires without Input Monitoring
        if !CGPreflightListenEventAccess(), globalMonitorToken == nil {
            globalMonitorToken = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.globalMonitorFiredWithoutPermission = true
                }
            }
        }

        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollCounterOnce()
            }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        counterTimer = timer
    }

    func stopCounterProbe() {
        counterTimer?.invalidate()
        counterTimer = nil
        isCounterPolling = false
        if let token = globalMonitorToken {
            NSEvent.removeMonitor(token)
            globalMonitorToken = nil
        }
    }

    func pollCounterOnce() {
        let keyDown = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let flags = CGEventSource.counterForEventType(.combinedSessionState, eventType: .flagsChanged)
        counterKeyDownCurrent = keyDown
        counterKeyDownDelta = keyDown &- counterKeyDownInitial
        counterFlagsChangedDelta = flags &- initialFlagsChanged
        secondsSinceLastKeyDown = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    // MARK: - Spike 3: Listen-Only CGEventTap + TCC Edge Cases

    func refreshPreflight() {
        let granted = CGPreflightListenEventAccess()
        preflightGranted = granted
        if granted {
            if tapPort == nil {
                startEventTap()
            }
        } else {
            if tapPort != nil {
                teardownEventTap()
                permissionState = .revokedWhileRunning
                lastDiagnosticNote = "Preflight flipped false while running -> fell back."
            } else if permissionState == .active {
                permissionState = .revokedWhileRunning
            }
        }
    }

    func requestInputMonitoring() {
        if CGPreflightListenEventAccess() {
            preflightGranted = true
            startEventTap()
            return
        }

        let start = ContinuousClock.now
        let granted = CGRequestListenEventAccess()
        let elapsed = ContinuousClock.now - start
        preflightGranted = CGPreflightListenEventAccess()

        if granted || preflightGranted {
            startEventTap()
            if tapPort == nil {
                permissionState = .grantedNeedsRelaunch
                lastDiagnosticNote = "Granted, but tap creation returned nil — relaunch needed."
            }
            return
        }

        // If CGRequestListenEventAccess returned almost instantly (<150ms),
        // macOS suppressed the dialog because the user previously denied or dismissed it.
        if elapsed < .milliseconds(150) {
            permissionState = .promptDidNotAppear
            lastDiagnosticNote = "CGRequestListenEventAccess() returned false in \(elapsed) without showing a prompt. Directing user to System Settings."
        } else {
            permissionState = .deniedByUser
            lastDiagnosticNote = "User declined the Input Monitoring prompt. Counter fallback remains active."
        }
    }

    func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
            lastDiagnosticNote = "Opened System Settings -> Privacy & Security -> Input Monitoring."
        }
    }

    func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
            if error == nil {
                Task { @MainActor in
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func handleAppBecameActive() {
        let nowGranted = CGPreflightListenEventAccess()
        let wasGranted = preflightGranted
        preflightGranted = nowGranted

        if nowGranted && tapPort == nil {
            startEventTap()
            if tapPort == nil {
                permissionState = .grantedNeedsRelaunch
                lastDiagnosticNote = "Preflight is true, but tap failed until relaunch."
            }
        } else if !nowGranted && wasGranted {
            teardownEventTap()
            permissionState = .revokedWhileRunning
            lastDiagnosticNote = "Permission revoked while app was backgrounded."
        } else if !nowGranted && permissionState == .promptDidNotAppear {
            // Even after user toggles Input Monitoring ON in System Settings,
            // macOS often caches TCC denial in the running process until relaunch.
            // Try creating the tap speculatively just in case, or inform user relaunch applies it.
            startEventTap()
            if tapPort == nil {
                permissionState = .grantedNeedsRelaunch
                lastDiagnosticNote = "If you just enabled Tew in System Settings, click Relaunch to activate the event tap."
            }
        }
    }

    func startEventTap() {
        guard tapPort == nil else { return }

        let mask = (1 << CGEventType.keyDown.rawValue)
        let contextPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: InputProbeController.eventTapCallback,
            userInfo: contextPtr
        ) else {
            lastDiagnosticNote = "CGEvent.tapCreate(.listenOnly) returned nil (preflight=\(CGPreflightListenEventAccess()))."
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        tapPort = port
        runLoopSource = source
        preflightGranted = true
        permissionState = .active
        lastDiagnosticNote = "Listen-only CGEventTap active."
    }

    func teardownEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            tapPort = nil
        }
    }

    private func handleTapEvent(category: KeyCategory) {
        tapEventCount += 1
        lastCategory = category.rawValue
    }

    private func handleTapDisabled(byUserInput: Bool) {
        if byUserInput {
            tapDisableRevokeCount += 1
            teardownEventTap()
            preflightGranted = CGPreflightListenEventAccess()
            permissionState = .revokedWhileRunning
            lastDiagnosticNote = "Received kCGEventTapDisabledByUserInput — tore down tap & fell back."
        } else {
            tapDisableTimeoutCount += 1
            if let port = tapPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            permissionState = .tapTimedOutReenabled
            lastDiagnosticNote = "Received kCGEventTapDisabledByTimeout — re-enabled tap."
        }
    }

    // Reduce key event to (timestamp, category) and discard keycode/characters immediately.
    private nonisolated static func categorize(keyCode: Int64, flags: CGEventFlags) -> KeyCategory {
        // Delete / Forward Delete
        if keyCode == 51 || keyCode == 117 {
            return .delete
        }
        // Command / Control shortcuts
        if flags.contains(.maskCommand) || flags.contains(.maskControl) {
            return .shortcut
        }
        // Standard US-ANSI left-hand hardware key codes
        let leftHandKeyCodes: Set<Int64> = [
            0, 1, 2, 3, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 17,
            18, 19, 20, 21, 23, 48, 50, 53, 57
        ]
        return leftHandKeyCodes.contains(keyCode) ? .leftHand : .rightHand
    }

    private nonisolated static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let controller = Unmanaged<InputProbeController>.fromOpaque(userInfo).takeUnretainedValue()

        if type == .tapDisabledByTimeout {
            Task { @MainActor in
                controller.handleTapDisabled(byUserInput: false)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByUserInput {
            Task { @MainActor in
                controller.handleTapDisabled(byUserInput: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let category = categorize(keyCode: keyCode, flags: flags)
            // Never read/log/store characters or keycodes beyond categorization.
            Task { @MainActor in
                controller.handleTapEvent(category: category)
            }
        }

        return Unmanaged.passUnretained(event)
    }
}
