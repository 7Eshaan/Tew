import AppKit
import QuartzCore
import SwiftUI

@main
@MainActor
final class TewAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var coordinator: PetCoordinator!
    private var islandWindow: NSWindow?
    // Collapsed island reports 48pt content + 20pt bottom padding = 68.
    private var islandContentHeight: CGFloat = 68
    private var islandClickMonitor: Any?
    private var islandGlobalClickMonitor: Any?
    private var onboardingWindow: NSWindow?
    private var hiddenMenuBarWindow: NSWindow?
    private var screenObserver: NSObjectProtocol?
    private var resignActiveObserver: NSObjectProtocol?

    static func main() {
        let app = NSApplication.shared
        let delegate = TewAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let args = ProcessInfo.processInfo.arguments
        let isEphemeral = args.contains("--verify-sleep")
        coordinator = PetCoordinator(ephemeral: isEphemeral)
        coordinator.onTogglePopoverRequested = { [weak self] in
            self?.togglePopover()
        }
        coordinator.onOpenSettingsRequested = { [weak self] in
            self?.showPopover(expanded: true, tab: .pet)
        }
        coordinator.onOpenAgentsSettingsRequested = { [weak self] in
            self?.showPopover(expanded: true, tab: .agents)
        }
        coordinator.onShowOnboardingRequested = { [weak self] in
            self?.closePopover()
            self?.showOnboardingWindow()
        }
        coordinator.onCheckMenuBarVisibilityRequested = { [weak self] in
            guard let self, let issue = self.coordinator.menuBar.detectVisibilityIssue() else { return }
            self.closePopover()
            self.showHiddenMenuBarWindow(reason: issue)
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.islandWindow?.isVisible == true {
                    self.positionIslandWindow()
                }
            }
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      !self.coordinator.isPresentingModalPanel,
                      self.islandWindow?.isVisible == true else { return }
                self.closePopover()
            }
        }

        if args.contains("--verify-sleep") {
            Task {
                await runSmokeVerification()
                NSApp.terminate(nil)
            }
            return
        }

        if args.contains("--settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.showPopover(expanded: true, tab: .pet)
            }
        } else if !args.contains("--background") {
            if !coordinator.preferences.hasCompletedOnboarding {
                showOnboardingWindow()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.showPopover()
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        if let obs = resignActiveObserver {
            NotificationCenter.default.removeObserver(obs)
            resignActiveObserver = nil
        }
        coordinator?.shutdown()
    }

    // MARK: - Unified Dynamic Island

    func togglePopover() {
        if islandWindow?.isVisible == true {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover(expanded: Bool = false, tab: IslandTab = .home) {
        guard coordinator.menuBar.statusItem.button != nil else { return }
        if islandWindow == nil {
            let expandedBinding = Binding<Bool>(
                get: { [weak self] in self?.coordinator.islandExpanded ?? false },
                set: { [weak self] newValue in
                    guard let self, self.coordinator.islandExpanded != newValue else { return }
                    self.coordinator.islandExpanded = newValue
                }
            )
            let view = PopoverView(
                coordinator: coordinator,
                inputMonitor: coordinator.inputMonitor,
                loginService: coordinator.loginService,
                usageMonitor: coordinator.usageMonitor,
                spriteManager: coordinator.spriteManager,
                updateChecker: coordinator.updateChecker,
                isExpanded: expandedBinding,
                onContentHeightChanged: { [weak self] height in
                    self?.updateIslandContentHeight(height)
                },
                onShowOnboarding: { [weak self] in
                    self?.closePopover()
                    self?.showOnboardingWindow()
                },
                onCheckMenuBarVisibility: { [weak self] in
                    guard let self, let issue = self.coordinator.menuBar.detectVisibilityIssue() else { return }
                    self.closePopover()
                    self.showHiddenMenuBarWindow(reason: issue)
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
            let hosting = NSHostingView(rootView: view)
            hosting.appearance = NSAppearance(named: .darkAqua)

            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 412, height: 96),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.backgroundColor = .clear
            win.isOpaque = false
            win.hasShadow = false
            win.level = .popUpMenu
            win.animationBehavior = .none
            win.collectionBehavior = [.fullScreenAuxiliary]
            win.delegate = self
            win.contentView = hosting
            islandWindow = win
        }

        coordinator.islandTab = tab
        coordinator.islandExpanded = expanded
        if !expanded {
            islandContentHeight = 68
        }
        positionIslandWindow()
        coordinator.isPopoverOpen = true
        NSApp.activate(ignoringOtherApps: true)
        islandWindow?.makeKeyAndOrderFront(nil)
        installIslandClickMonitor()
    }

    func closePopover() {
        removeIslandClickMonitor()
        islandWindow?.orderOut(nil)
        islandContentHeight = 68
        coordinator.islandExpanded = false
        coordinator.islandTab = .home
        coordinator.isPopoverOpen = false
    }

    /// Island window frame: fixed width, height = last reported content
    /// height, top anchored flush against the menu bar under the status item.
    private func positionIslandWindow() {
        guard let win = islandWindow,
              let buttonWindow = coordinator.menuBar.statusItem.button?.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width: CGFloat = 412
        let height = min(max(islandContentHeight, 60), visible.height)
        var x = buttonWindow.frame.midX - width / 2
        x = min(max(x, visible.minX + 6), max(visible.minX + 6, visible.maxX - width - 6))
        let top = visible.maxY
        win.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: false)
    }

    private func updateIslandContentHeight(_ height: CGFloat) {
        guard islandWindow?.isVisible == true, height > 10, abs(islandContentHeight - height) > 0.5 else { return }
        islandContentHeight = height
        positionIslandWindow()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win === islandWindow, win.isVisible else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self,
                  !self.coordinator.isPresentingModalPanel,
                  let win = self.islandWindow,
                  win.isVisible,
                  !NSApp.isActive else { return }
            self.closePopover()
        }
    }

    private func installIslandClickMonitor() {
        removeIslandClickMonitor()
        islandClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, !self.coordinator.isPresentingModalPanel, let win = self.islandWindow else { return event }
            if event.window == win { return event }
            if event.window == self.coordinator.menuBar.statusItem.button?.window { return event }
            let location = NSEvent.mouseLocation
            if !win.frame.contains(location) {
                self.closePopover()
            }
            return event
        }
        islandGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !self.coordinator.isPresentingModalPanel, let win = self.islandWindow, win.isVisible else { return }
            let location = NSEvent.mouseLocation
            if win.frame.contains(location) { return }
            if let buttonFrame = self.coordinator.menuBar.statusItem.button?.window?.frame,
               buttonFrame.contains(location) { return }
            self.closePopover()
        }
    }

    private func removeIslandClickMonitor() {
        if let monitor = islandClickMonitor {
            NSEvent.removeMonitor(monitor)
            islandClickMonitor = nil
        }
        if let monitor = islandGlobalClickMonitor {
            NSEvent.removeMonitor(monitor)
            islandGlobalClickMonitor = nil
        }
    }

    // MARK: - Auxiliary Windows (Onboarding, Menu Bar Help)

    func showOnboardingWindow() {
        let view = OnboardingWindowView(
            coordinator: coordinator,
            inputMonitor: coordinator.inputMonitor,
            loginService: coordinator.loginService,
            onFinish: { [weak self] in
                self?.onboardingWindow?.close()
                self?.showPopover()
            }
        )
        let hosting = NSHostingView(rootView: view)
        if let win = onboardingWindow {
            win.contentView = hosting
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 468, height: 470),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: .darkAqua)
        win.title = "Welcome to Tew"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow = win
    }

    private func showHiddenMenuBarWindow(reason: String) {
        let view = HiddenMenuBarWindowView(
            coordinator: coordinator,
            reason: reason,
            onOpenSettings: { [weak self] in
                self?.hiddenMenuBarWindow?.close()
                self?.showPopover(expanded: true, tab: .pet)
            },
            onDismiss: { [weak self] in
                self?.hiddenMenuBarWindow?.close()
            }
        )
        let hosting = NSHostingView(rootView: view)
        if let win = hiddenMenuBarWindow {
            win.contentView = hosting
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: .darkAqua)
        win.title = "Tew — Menu Bar Visibility"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        hiddenMenuBarWindow = win
    }

    private func runSmokeVerification() async {
        coordinator.stateMachine.sleepTimeoutSeconds = 2.0

        let typingTask = Task { @MainActor [weak self] in
            var isLeft = true
            while !Task.isCancelled {
                guard let self else { break }
                self.coordinator.triggerTap(isLeft: isLeft)
                isLeft.toggle()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        try? await Task.sleep(for: .seconds(2.0))
        typingTask.cancel()
        let typingSnap = coordinator.snapshot

        try? await Task.sleep(for: .seconds(6.0))

        let sleepWallStart = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var rusageStart = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &rusageStart) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        try? await Task.sleep(for: .seconds(4.0))
        let sleepWallEnd = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var rusageEnd = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &rusageEnd) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        let cpuDelta = (rusageEnd.ri_user_time + rusageEnd.ri_system_time) - (rusageStart.ri_user_time + rusageStart.ri_system_time)
        let asleepCPU = (Double(cpuDelta) / Double(max(1, sleepWallEnd - sleepWallStart))) * 100.0

        let asleepSnap = coordinator.snapshot

        print(String(
            format: "TYPING state=%@ kpm=%.1f",
            typingSnap.state.rawValue, typingSnap.liveKPM
        ))
        print(String(
            format: "ASLEEP state=%@ isFullyAsleep=%@ cpu=%.4f%%",
            asleepSnap.state.rawValue,
            String(coordinator.stateMachine.isFullyAsleep),
            asleepCPU
        ))
        fflush(stdout)
    }
}
