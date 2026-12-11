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
    private var previewWindow: NSWindow?
    private var shareWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var hiddenMenuBarWindow: NSWindow?
    private var screenObserver: NSObjectProtocol?

    static func main() {
        let app = NSApplication.shared
        let delegate = TewAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let args = ProcessInfo.processInfo.arguments
        let isEphemeral = args.contains("--verify-sleep") || args.contains(where: { $0.hasPrefix("--export-demo-gif=") })
        coordinator = PetCoordinator(ephemeral: isEphemeral)
        coordinator.onTogglePopoverRequested = { [weak self] in
            self?.togglePopover()
        }
        coordinator.onOpenPreviewRequested = { [weak self] in
            self?.closePopover()
            self?.showPreviewWindow()
        }
        coordinator.onOpenSharePreviewRequested = { [weak self] in
            self?.showShareWindow()
        }
        coordinator.onOpenIslandSettingsRequested = { [weak self] in
            guard let self else { return }
            // Same island window/style, expanded into its settings page.
            // (showPopover resets these flags, so set them after showing.)
            self.showPopover()
            self.coordinator.islandSettingsPresented = true
            self.coordinator.islandExpanded = true
        }
        coordinator.onOpenAgentsSettingsRequested = { [weak self] in
            self?.closePopover()
            self?.showPreviewWindow(initialTab: .agents)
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
                self.checkMenuBarVisibilityAfterDelay()
            }
        }

        // Primary island dismissal: clicking into another app resigns our
        // activation. (Global mouse monitors don't reliably receive
        // synthetic clicks, and own-window switches keep us active.)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.islandWindow?.isVisible == true else { return }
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

        if let gifOutPath = args.first(where: { $0.hasPrefix("--export-demo-gif=") })?
            .replacingOccurrences(of: "--export-demo-gif=", with: "") {
            let url = URL(fileURLWithPath: gifOutPath)
            let selection = coordinator.activeSpriteSelection
            Task {
                try? await PetSnapshotRenderer.exportTypingGIF(selection: selection, to: url)
                NSApp.terminate(nil)
            }
            return
        }

        if args.contains("--preview") {
            showPreviewWindow()
        } else if !args.contains("--background") {
            if !coordinator.preferences.hasCompletedOnboarding {
                showOnboardingWindow()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.showPopover()
                }
            }
            checkMenuBarVisibilityAfterDelay()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let obs = screenObserver {
            NotificationCenter.default.removeObserver(obs)
            screenObserver = nil
        }
        coordinator?.shutdown()
    }

    // MARK: - Dynamic Island capsule

    func togglePopover() {
        if islandWindow?.isVisible == true {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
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
                isExpanded: expandedBinding,
                onContentHeightChanged: { [weak self] height in
                    self?.updateIslandContentHeight(height)
                },
                onShareDay: { [weak self] in
                    self?.showShareWindow()
                },
                onOpenAgentSettings: { [weak self] in
                    self?.closePopover()
                    self?.showPreviewWindow(initialTab: .agents)
                },
                onOpenSettings: { [weak self] in
                    self?.closePopover()
                    self?.showPreviewWindow()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
            let hosting = NSHostingView(rootView: view)
            hosting.appearance = NSAppearance(named: .darkAqua)

            // Transparent window sized to the SwiftUI content. The frame is
            // re-anchored on every geometry report (i.e. every frame of the
            // expand/collapse spring), so the window can never lag behind
            // and clip the panel — the old one-shot resize raced the spring.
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

        coordinator.islandExpanded = false
        coordinator.islandSettingsPresented = false
        islandContentHeight = 68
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
        coordinator.islandSettingsPresented = false
        coordinator.isPopoverOpen = false
    }

    /// Island window frame: fixed width, height = last reported content
    /// height, top anchored just below the menu bar under the status item.
    private func positionIslandWindow() {
        guard let win = islandWindow,
              let buttonWindow = coordinator.menuBar.statusItem.button?.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width: CGFloat = 412
        let height = min(max(islandContentHeight, 60), visible.height)
        var x = buttonWindow.frame.midX - width / 2
        x = min(max(x, visible.minX + 6), max(visible.minX + 6, visible.maxX - width - 6))
        let top = visible.maxY - 2
        win.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: false)
    }

    private func updateIslandContentHeight(_ height: CGFloat) {
        guard islandWindow?.isVisible == true, height > 10, abs(islandContentHeight - height) > 0.5 else { return }
        islandContentHeight = height
        positionIslandWindow()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win === islandWindow, win.isVisible else { return }
        // Deferred so a status-item toggle in the same click can win the race.
        // NOTE: isKeyWindow is app-scoped (stays true after an app switch),
        // so dismissal keys off app activation, not key-window status.
        // Switching to our own Settings/Share windows keeps the app active
        // and must not dismiss (those paths close the island explicitly).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, let win = self.islandWindow, win.isVisible, !NSApp.isActive else { return }
            self.closePopover()
        }
    }

    private func installIslandClickMonitor() {
        removeIslandClickMonitor()
        // Local: clicks on our own other windows (Settings, Share, ...).
        islandClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let win = self.islandWindow else { return event }
            if event.window == win { return event }
            if event.window == self.coordinator.menuBar.statusItem.button?.window { return event }
            let location = NSEvent.mouseLocation
            if !win.frame.contains(location) {
                self.closePopover()
            }
            return event
        }
        // Global: clicks in other apps (primary outside-click dismissal;
        // local monitors never see those events).
        islandGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, let win = self.islandWindow, win.isVisible else { return }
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

    // MARK: - Windows

    func showPreviewWindow(initialTab: SettingsTab = .customization) {
        let view = SettingsWindowView(
            coordinator: coordinator,
            inputMonitor: coordinator.inputMonitor,
            spriteManager: coordinator.spriteManager,
            loginService: coordinator.loginService,
            updateChecker: coordinator.updateChecker,
            onShowOnboarding: { [weak self] in
                self?.showOnboardingWindow()
            },
            initialTab: initialTab
        )
        let hosting = NSHostingView(rootView: view)

        // Recreate content on every show (like Share/Onboarding) so the
        // initial tab is honoured even if the window already exists.
        if let win = previewWindow {
            win.contentView = hosting
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 590),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: .darkAqua)
        win.title = "Tew — Settings & Customization"
        // Full-bleed black like the island panels: no grey title bar strip;
        // traffic lights float over the content (tab bar clears them).
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        previewWindow = win
    }

    func showShareWindow() {
        closePopover()
        let view = ShareDayWindowView(coordinator: coordinator)
        let hosting = NSHostingView(rootView: view)
        if let win = shareWindow {
            win.contentView = hosting
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 676, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: .darkAqua)
        win.title = "Share My Day with \(coordinator.preferences.petName)"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        shareWindow = win
    }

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
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        win.appearance = NSAppearance(named: .darkAqua)
        win.title = "Welcome to Tew"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow = win
    }

    private func checkMenuBarVisibilityAfterDelay() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self else { return }
            if let issue = self.coordinator.menuBar.detectVisibilityIssue() {
                self.showHiddenMenuBarWindow(reason: issue)
            }
        }
    }

    private func showHiddenMenuBarWindow(reason: String) {
        let view = HiddenMenuBarWindowView(
            coordinator: coordinator,
            reason: reason,
            onOpenSettings: { [weak self] in
                self?.hiddenMenuBarWindow?.close()
                self?.showPreviewWindow()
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
        coordinator.sleepTimeoutSeconds = 2.0
        coordinator.manualKPM = 650.0
        coordinator.useManualSlider = true
        try? await Task.sleep(for: .seconds(2.0))
        let typingSnap = coordinator.snapshot
        let typingCPU = coordinator.liveCPUPercent
        let typingMem = coordinator.liveMemoryMB
        let typingDisplayLink = coordinator.displayLinkActive

        coordinator.useManualSlider = false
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
        let asleepDisplayLink = coordinator.displayLinkActive
        let asleepMem = coordinator.liveMemoryMB

        print(String(
            format: "TYPING state=%@ kpm=%.1f cpu=%.3f%% mem=%.2fMB displayLink=%@",
            typingSnap.state.rawValue, typingSnap.liveKPM, typingCPU, typingMem, String(typingDisplayLink)
        ))
        print(String(
            format: "ASLEEP state=%@ isFullyAsleep=%@ displayLink=%@ cpu=%.4f%% mem=%.2fMB",
            asleepSnap.state.rawValue,
            String(coordinator.stateMachine.isFullyAsleep),
            String(asleepDisplayLink),
            asleepCPU,
            asleepMem
        ))
        fflush(stdout)
    }
}
