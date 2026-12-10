import AppKit
import CoreGraphics
import Foundation
import TewCore

enum InputMode: String, Sendable {
    case eventTapActive = "Input Monitoring Active (Precise)"
    case permissionFreeCounter = "Permission-Free Mode (Counter)"
    case deniedFallback = "Permission Declined (Counter Fallback)"
    case promptSuppressedFallback = "Enable in System Settings (Counter Fallback)"
    case needsRelaunch = "Relaunch Required to Activate Tap"
    case revokedFallback = "Permission Revoked (Counter Fallback)"
}

@MainActor
final class InputMonitorService: ObservableObject {
    @Published private(set) var hasPermission: Bool = false
    @Published private(set) var mode: InputMode = .permissionFreeCounter
    @Published private(set) var keyEventsObserved: Int = 0

    var onKeyEvent: ((ReducedKeyEvent) -> Void)?
    var onCounterDelta: ((UInt32) -> Void)?

    private var tapPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var counterTimer: Timer?
    private var lastCounterValue: UInt32 = 0
    private var isSleeping: Bool = false
    private var activeObserver: NSObjectProtocol?

    init() {
        lastCounterValue = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        refreshAndStart()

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
        stopCounterTimer()
        teardownTap()
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
            activeObserver = nil
        }
    }

    func refreshAndStart() {
        let granted = CGPreflightListenEventAccess()
        hasPermission = granted
        if granted {
            if tapPort == nil {
                startTap()
            }
        } else {
            if tapPort != nil {
                teardownTap()
                mode = .revokedFallback
            } else if mode == .eventTapActive {
                mode = .revokedFallback
            } else if mode != .deniedFallback && mode != .promptSuppressedFallback && mode != .needsRelaunch {
                mode = .permissionFreeCounter
            }
            ensureCounterTimer(sleeping: isSleeping)
        }
    }

    /// Adjusts fallback polling when the pet sleeps.
    /// When `CGEventTap` is active, ZERO timers run at all — Mach port events wake the pet directly.
    func setSleeping(_ sleeping: Bool) {
        isSleeping = sleeping
        if tapPort != nil {
            stopCounterTimer()
        } else {
            ensureCounterTimer(sleeping: sleeping)
        }
    }

    func requestInputMonitoring() {
        if CGPreflightListenEventAccess() {
            hasPermission = true
            startTap()
            return
        }

        let start = ContinuousClock.now
        let granted = CGRequestListenEventAccess()
        let elapsed = ContinuousClock.now - start
        hasPermission = CGPreflightListenEventAccess()

        if granted || hasPermission {
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
            }
            return
        }

        if elapsed < .milliseconds(150) {
            mode = .promptSuppressedFallback
        } else {
            mode = .deniedFallback
        }
        ensureCounterTimer(sleeping: isSleeping)
    }

    func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func relaunchApp() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            if error == nil {
                Task { @MainActor in
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func handleAppBecameActive() {
        let nowGranted = CGPreflightListenEventAccess()
        let wasGranted = hasPermission
        hasPermission = nowGranted

        if nowGranted && tapPort == nil {
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
            }
        } else if !nowGranted && wasGranted {
            teardownTap()
            mode = .revokedFallback
            ensureCounterTimer(sleeping: isSleeping)
        } else if !nowGranted && (mode == .promptSuppressedFallback || mode == .deniedFallback) {
            // Try creating tap in case permission just changed; macOS often requires relaunch
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
            }
        }
    }

    private func startTap() {
        guard tapPort == nil else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let contextPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: InputMonitorService.eventTapCallback,
            userInfo: contextPtr
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        tapPort = port
        runLoopSource = source
        hasPermission = true
        mode = .eventTapActive
        stopCounterTimer()
    }

    private func teardownTap() {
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

    private func ensureCounterTimer(sleeping: Bool) {
        stopCounterTimer()
        lastCounterValue = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)

        // Coalesced lightweight polling ONLY when Input Monitoring tap is unavailable
        let interval: TimeInterval = sleeping ? 1.0 : 0.05
        let tolerance: TimeInterval = sleeping ? 0.5 : 0.015
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollCounter()
            }
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        counterTimer = timer
    }

    private func stopCounterTimer() {
        counterTimer?.invalidate()
        counterTimer = nil
    }

    private func pollCounter() {
        let current = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let delta = current &- lastCounterValue
        if delta > 0 {
            lastCounterValue = current
            keyEventsObserved += Int(delta)
            onCounterDelta?(delta)
        }
    }

    private func handleTapKeyEvent(_ event: ReducedKeyEvent) {
        keyEventsObserved += 1
        onKeyEvent?(event)
    }

    private func handleTapDisabled(byUserInput: Bool) {
        if byUserInput {
            teardownTap()
            hasPermission = CGPreflightListenEventAccess()
            mode = .revokedFallback
            ensureCounterTimer(sleeping: isSleeping)
        } else if let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: true)
        }
    }

    private nonisolated static let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let service = Unmanaged<InputMonitorService>.fromOpaque(userInfo).takeUnretainedValue()

        if type == .tapDisabledByTimeout {
            Task { @MainActor in
                service.handleTapDisabled(byUserInput: false)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByUserInput {
            Task { @MainActor in
                service.handleTapDisabled(byUserInput: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let hasShortcut = flags.contains(.maskCommand) || flags.contains(.maskControl)
            let category = KeyCategory.classify(keyCode: keyCode, hasCommandOrControl: hasShortcut)
            let timestamp = ProcessInfo.processInfo.systemUptime
            let reduced = ReducedKeyEvent(timestamp: timestamp, category: category)

            Task { @MainActor in
                service.handleTapKeyEvent(reduced)
            }
        }

        return Unmanaged.passUnretained(event)
    }
}
