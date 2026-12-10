import AppKit
import SwiftUI

@main
@MainActor
final class TewAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var coordinator: PetCoordinator!
    private var popover: NSPopover?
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
        coordinator = PetCoordinator()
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

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkMenuBarVisibilityAfterDelay()
            }
        }

        let args = ProcessInfo.processInfo.arguments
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
            try? PetSnapshotRenderer.exportTypingGIF(selection: coordinator.activeSpriteSelection, to: url)
            NSApp.terminate(nil)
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

    // MARK: - Popover

    func togglePopover() {
        if let pop = popover, pop.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    func showPopover() {
        guard let button = coordinator.menuBar.statusItem.button else { return }
        if popover == nil {
            let pop = NSPopover()
            pop.behavior = .transient
            pop.animates = true
            pop.delegate = self

            let view = PopoverView(
                coordinator: coordinator,
                inputMonitor: coordinator.inputMonitor,
                onShareDay: { [weak self] in
                    self?.showShareWindow()
                },
                onOpenSettings: { [weak self] in
                    self?.closePopover()
                    self?.showPreviewWindow()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
            pop.contentViewController = NSHostingController(rootView: view)
            popover = pop
        }

        coordinator.isPopoverOpen = true
        NSApp.activate(ignoringOtherApps: true)
        popover?.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
    }

    func closePopover() {
        popover?.performClose(nil)
        coordinator.isPopoverOpen = false
    }

    func popoverDidClose(_ notification: Notification) {
        coordinator.isPopoverOpen = false
    }

    // MARK: - Windows

    func showPreviewWindow() {
        if let win = previewWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = SettingsWindowView(
            coordinator: coordinator,
            inputMonitor: coordinator.inputMonitor,
            spriteManager: coordinator.spriteManager,
            micMonitor: coordinator.micMonitor,
            soundEngine: coordinator.soundEngine,
            loginService: coordinator.loginService,
            updateChecker: coordinator.updateChecker,
            onShowOnboarding: { [weak self] in
                self?.showOnboardingWindow()
            }
        )
        let hosting = NSHostingView(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 590),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Tew — Settings & Customization"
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
        coordinator.manualWPM = 130.0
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
            format: "TYPING state=%@ wpm=%.1f cpu=%.3f%% mem=%.2fMB displayLink=%@",
            typingSnap.state.rawValue, typingSnap.liveWPM, typingCPU, typingMem, String(typingDisplayLink)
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
