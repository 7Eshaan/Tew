import AppKit
@preconcurrency import CoreFoundation
import CoreGraphics
import Foundation
import TewCore

enum InputMode: String, Sendable {
    case eventTapActive = "Keystroke Counter Active"
    case permissionFreeCounter = "Permission-Free Mode"
    case deniedFallback = "Permission Declined (Counter Paused)"
    case promptSuppressedFallback = "Enable in System Settings (Counter Paused)"
    case needsRelaunch = "Relaunch Required to Activate Counter"
    case revokedFallback = "Permission Revoked (Counter Paused)"
}

private final class SendableBox<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

/// Dedicated high-QoS counter poller isolated to its own serial `.userInteractive` queue.
private final class CounterPoller: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.tew.input.counter", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var lastValue: UInt32 = 0
    private var hasInitializedCounter: Bool = false
    private var sleeping: Bool = false

    var onDeltaMain: ((UInt32) -> Void)?

    func configure(sleeping: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.timer != nil && self.sleeping == sleeping {
                return
            }
            if !self.hasInitializedCounter {
                self.lastValue = CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
                self.hasInitializedCounter = true
            }
            self.sleeping = sleeping
            self.scheduleTimerOnQueue(sleeping: sleeping)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
            self?.hasInitializedCounter = false
        }
    }

    private func scheduleTimerOnQueue(sleeping: Bool) {
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)

        let intervalMs: Int
        let leewayNs: Int
        if sleeping {
            // Pet asleep + no event tap: poll slowly just to notice the next
            // keystroke and wake. 100 ms keeps wake latency imperceptible
            // while dropping wakeups 5x vs the awake rate. (Tap mode
            // stops this poller entirely — the tap itself wakes the pet.)
            intervalMs = 100
            leewayNs = 25_000_000
        } else {
            intervalMs = 16
            leewayNs = 4_000_000
        }

        t.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .nanoseconds(leewayNs)
        )
        t.setEventHandler { [weak self] in
            self?.pollOnQueue()
        }
        t.resume()
        timer = t
    }

    private func pollOnQueue() {
        let current = CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
        let delta = current &- lastValue

        if delta > 0 {
            lastValue = current

            let mainCallback = onDeltaMain
            Task { @MainActor in
                mainCallback?(delta)
            }
        }
    }
}

@MainActor
final class InputMonitorService: ObservableObject {
    @Published private(set) var hasPermission: Bool = false
    @Published private(set) var mode: InputMode = .permissionFreeCounter
    @Published private(set) var keyEventsObserved: Int = 0
    /// True only while the listen-only CGEventTap is running — the sole source
    /// of precise keystroke counting. False in permission-free counter mode.
    @Published private(set) var isCountingActive: Bool = false

    var onKeyEvent: ((ReducedKeyEvent) -> Void)?
    /// Precise (tap-delivered) keystroke observations for the keystroke counter.
    var onCountingEvent: ((KeystrokeObservation) -> Void)?
    var onCounterDelta: ((UInt32) -> Void)?
    /// Fired synchronously whenever `isCountingActive` changes so `KeystrokeCounter` stays in lockstep.
    var onCountingActiveChanged: ((Bool) -> Void)?

    private var nextCountingSequence: UInt64 = 0

    private var tapPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapThread: Thread?
    private var tapRunLoop: CFRunLoop?

    private let counterPoller = CounterPoller()
    private var isSleeping: Bool = false
    private var activeObserver: NSObjectProtocol?

    init() {
        counterPoller.onDeltaMain = { [weak self] delta in
            Task { @MainActor [weak self] in
                self?.handleCounterDeltaOnMain(delta)
            }
        }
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
        counterPoller.stop()
        teardownTap()
        if let observer = activeObserver {
            NotificationCenter.default.removeObserver(observer)
            activeObserver = nil
        }
    }

    func refreshAndStart() {
        let granted = CGPreflightListenEventAccess()

        // Never tear down an already-running, enabled tap just because
        // CGPreflightListenEventAccess() returned a stale process-cached false.
        if let port = tapPort {
            if CGEvent.tapIsEnabled(tap: port) {
                hasPermission = true
                mode = .eventTapActive
                syncCountingActive()
                return
            } else {
                teardownTap()
                hasPermission = granted
                mode = .revokedFallback
                ensureCounterTimer(sleeping: isSleeping)
                syncCountingActive()
                return
            }
        }

        hasPermission = granted
        if granted {
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
                ensureCounterTimer(sleeping: isSleeping)
            }
        } else if mode == .promptSuppressedFallback || mode == .deniedFallback || mode == .needsRelaunch {
            // User already initiated enabling and returned from System Settings:
            // try creating the tap directly; if macOS requires a relaunch to pick up
            // the new TCC grant, surface `.needsRelaunch`.
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
                ensureCounterTimer(sleeping: isSleeping)
            }
        } else {
            if mode == .eventTapActive {
                mode = .revokedFallback
            } else {
                mode = .permissionFreeCounter
            }
            ensureCounterTimer(sleeping: isSleeping)
        }
        syncCountingActive()
    }

    /// Adjusts fallback polling & App Nap activity when the pet sleeps.
    /// When `CGEventTap` is active, ZERO timers run at all — Mach port events wake the pet directly.
    func setSleeping(_ sleeping: Bool) {
        guard isSleeping != sleeping else { return }
        isSleeping = sleeping
        if tapPort != nil {
            counterPoller.stop()
        } else {
            ensureCounterTimer(sleeping: sleeping)
        }
    }

    func requestInputMonitoring() {
        if let port = tapPort, CGEvent.tapIsEnabled(tap: port) {
            hasPermission = true
            mode = .eventTapActive
            syncCountingActive()
            return
        }

        if CGPreflightListenEventAccess() {
            hasPermission = true
            startTap()
            if tapPort == nil {
                mode = .needsRelaunch
                ensureCounterTimer(sleeping: isSleeping)
            }
            return
        }

        let start = ContinuousClock.now
        let granted = CGRequestListenEventAccess()
        let elapsed = ContinuousClock.now - start

        // Always attempt creating the listen-only tap right after the user explicitly
        // clicks Enable — CGPreflightListenEventAccess() can stay process-cached `false`
        // even when TCC allows tapCreate immediately.
        startTap()
        if tapPort != nil {
            return
        }

        hasPermission = granted || CGPreflightListenEventAccess()
        if hasPermission {
            mode = .needsRelaunch
        } else if elapsed < .milliseconds(150) {
            mode = .promptSuppressedFallback
            openInputMonitoringSettings()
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
        let bundlePath = Bundle.main.bundleURL.path
        let pid = ProcessInfo.processInfo.processIdentifier
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = [
            "-c",
            "for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do kill -0 \"$1\" 2>/dev/null || break; sleep 0.05; done; /usr/bin/open \"$2\"",
            "_",
            "\(pid)",
            bundlePath
        ]
        if (try? task.run()) != nil {
            NSApp.terminate(nil)
            return
        }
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
        refreshAndStart()
    }

    // MARK: - Dedicated High-Priority CGEventTap Thread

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
        guard let source else {
            CFMachPortInvalidate(port)
            return
        }

        guard let (thread, rl) = Self.spawnTapThread(source: source) else {
            CFMachPortInvalidate(port)
            return
        }

        CGEvent.tapEnable(tap: port, enable: true)

        tapPort = port
        runLoopSource = source
        tapThread = thread
        tapRunLoop = rl
        hasPermission = true
        mode = .eventTapActive
        counterPoller.stop()
        syncCountingActive()
    }

    private func syncCountingActive() {
        let active = tapPort != nil
        if isCountingActive != active {
            isCountingActive = active
            onCountingActiveChanged?(active)
        }
    }

    private func teardownTap() {
        if let rl = tapRunLoop, let source = runLoopSource {
            Self.stopTapThread(runLoop: rl, source: source)
        }
        tapRunLoop = nil
        runLoopSource = nil
        tapThread = nil

        if let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            tapPort = nil
        }
        syncCountingActive()
    }

    private nonisolated static func spawnTapThread(source: CFRunLoopSource) -> (Thread, CFRunLoop)? {
        let sem = DispatchSemaphore(value: 0)
        let sourceBox = SendableBox(source)
        let rlBox = SendableBox<CFRunLoop?>(nil)

        let thread = Thread {
            let rl = CFRunLoopGetCurrent()
            CFRunLoopAddSource(rl, sourceBox.value, .commonModes)
            rlBox.value = rl
            sem.signal()
            CFRunLoopRun()
        }
        thread.name = "com.tew.input-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        sem.wait()

        guard let rl = rlBox.value else { return nil }
        return (thread, rl)
    }

    private nonisolated static func stopTapThread(runLoop: CFRunLoop, source: CFRunLoopSource) {
        let sourceBox = SendableBox(source)
        let rlBox = SendableBox(runLoop)
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
            CFRunLoopRemoveSource(rlBox.value, sourceBox.value, .commonModes)
            CFRunLoopStop(rlBox.value)
        }
        CFRunLoopWakeUp(runLoop)
    }

    // MARK: - Dedicated High-QoS Adaptive Counter Mode (Permission-Free Fallback)

    private func ensureCounterTimer(sleeping: Bool) {
        counterPoller.configure(sleeping: sleeping)
    }

    private func handleCounterDeltaOnMain(_ delta: UInt32) {
        keyEventsObserved += Int(delta)
        onCounterDelta?(delta)
    }

    private func handleTapKeyEvent(_ event: ReducedKeyEvent, isRepeat: Bool) {
        keyEventsObserved += 1
        nextCountingSequence &+= 1
        let observation = KeystrokeObservation(
            kind: .keyDown,
            timestamp: Date().timeIntervalSince1970,
            isRepeat: isRepeat,
            sequence: nextCountingSequence
        )
        onKeyEvent?(event)
        onCountingEvent?(observation)
    }

    private func handleTapDisabled(byUserInput: Bool) {
        let interruption: EventTapInterruption = byUserInput ? .disabledByUserInput : .timeout
        switch KeystrokeTapRecovery.action(for: interruption) {
        case .tearDownTap:
            teardownTap()
            hasPermission = CGPreflightListenEventAccess()
            mode = .revokedFallback
            ensureCounterTimer(sleeping: isSleeping)
        case .reEnableTap:
            if let port = tapPort {
                CGEvent.tapEnable(tap: port, enable: true)
            }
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
            // The tap mask subscribes to keyDown only: key-up and modifier-only
            // (flagsChanged) events never reach this callback, and key repeats
            // are delivered as keyDown events flagged autorepeat.
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let hasShortcut = flags.contains(.maskCommand) || flags.contains(.maskControl)
            let category = KeyCategory.classify(keyCode: keyCode, hasCommandOrControl: hasShortcut)
            let timestamp = ProcessInfo.processInfo.systemUptime
            let reduced = ReducedKeyEvent(timestamp: timestamp, category: category)

            Task { @MainActor in
                service.handleTapKeyEvent(reduced, isRepeat: isRepeat)
            }
        }

        return Unmanaged.passUnretained(event)
    }
}
