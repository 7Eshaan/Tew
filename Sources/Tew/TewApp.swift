import AppKit
import SwiftUI

@main
@MainActor
final class TewAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var coordinator: PetCoordinator!
    private var popover: NSPopover?
    private var previewWindow: NSWindow?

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
            self?.showSharePlaceholder()
        }

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--verify-sleep") {
            Task {
                await runSmokeVerification()
                NSApp.terminate(nil)
            }
            return
        }

        if args.contains("--preview") {
            showPreviewWindow()
        } else if !args.contains("--background") {
            // Briefly open the popover on launch so the user sees Tew right away
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.showPopover()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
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
                    self?.showSharePlaceholder()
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
            soundEngine: coordinator.soundEngine
        )
        let hosting = NSHostingView(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 540),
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

    private func showSharePlaceholder() {
        closePopover()
        let alert = NSAlert()
        alert.messageText = "Share My Day"
        alert.informativeText = "One-click share card & GIF/video export will be added in Milestone 5."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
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
