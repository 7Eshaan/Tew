import AppKit
import SwiftUI

@main
@MainActor
final class TewAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: PetCoordinator!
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
        coordinator.onOpenPreviewRequested = { [weak self] in
            self?.showPreviewWindow()
        }

        let args = ProcessInfo.processInfo.arguments
        if args.contains("--verify-sleep") {
            Task {
                await runSmokeVerification()
                NSApp.terminate(nil)
            }
            return
        }

        if !args.contains("--background") {
            showPreviewWindow()
        }
    }

    private func runSmokeVerification() async {
        // 1. Simulate typing at 130 WPM via slider for 2.0s and measure active CPU/memory
        coordinator.sleepTimeoutSeconds = 2.0
        coordinator.manualWPM = 130.0
        coordinator.useManualSlider = true
        try? await Task.sleep(for: .seconds(2.0))
        let typingSnap = coordinator.snapshot
        let typingCPU = coordinator.liveCPUPercent
        let typingMem = coordinator.liveMemoryMB
        let typingDisplayLink = coordinator.displayLinkActive

        // 2. Stop slider and wait for winded + 2s sleep timeout -> verify displayLink pauses
        coordinator.useManualSlider = false
        try? await Task.sleep(for: .seconds(6.0))

        // Measure actual CPU over 4 seconds while asleep (should be ~0.00% with 0 displayLink ticks)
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

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.shutdown()
    }

    func showPreviewWindow() {
        if let win = previewWindow {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = AnimationPreviewWindowView(
            coordinator: coordinator,
            inputMonitor: coordinator.inputMonitor
        )
        let hosting = NSHostingView(rootView: view)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Tew — Animation Preview & Feel Tuning"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        previewWindow = win
    }
}
