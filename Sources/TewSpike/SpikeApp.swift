import AppKit
import SwiftUI

@main
@MainActor
final class SpikeAppDelegate: NSObject, NSApplicationDelegate {
    private var benchmarkController: StatusBarBenchmarkController!
    private var inputProbe: InputProbeController!
    private var window: NSWindow?

    static func main() {
        let app = NSApplication.shared
        let delegate = SpikeAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        let isAutomated = args.contains("--benchmark")

        benchmarkController = StatusBarBenchmarkController()
        inputProbe = InputProbeController()

        if isAutomated {
            NSApp.setActivationPolicy(.accessory)
            let modeFilter = args.first { $0.hasPrefix("--mode=") }?
                .replacingOccurrences(of: "--mode=", with: "")
            let duration = args.first { $0.hasPrefix("--duration=") }
                .flatMap { Double($0.replacingOccurrences(of: "--duration=", with: "")) } ?? 5.0

            Task {
                await runAutomatedBenchmarks(modeFilter: modeFilter, duration: duration)
                NSApp.terminate(nil)
            }
            return
        }

        NSApp.setActivationPolicy(.regular)
        let contentView = SpikeWindowView(
            inputProbe: inputProbe,
            benchmarkController: benchmarkController
        )
        let hosting = NSHostingView(rootView: contentView)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 480),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Tew — Step 0 Spikes"
        win.contentView = hosting
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }

    func applicationWillTerminate(_ notification: Notification) {
        inputProbe?.shutdown()
    }

    private func runAutomatedBenchmarks(modeFilter: String?, duration: Double) async {
        print("DISPLAYS: \(ProcessMetrics.displaySummary())")
        print("PREFLIGHT_LISTEN_EVENT: \(CGPreflightListenEventAccess())")
        let c1 = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        let s1 = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        print("COUNTER_KEYDOWN_INITIAL: \(c1) secondsSinceLast: \(String(format: "%.3f", s1))")

        let tapAttempt = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: { _, _, event, _ in Unmanaged.passUnretained(event) },
            userInfo: nil
        )
        print("TAP_CREATE_WITHOUT_PERMISSION: \(tapAttempt != nil ? "CREATED" : "NIL")")
        if let tapAttempt {
            CFMachPortInvalidate(tapAttempt)
        }

        let modes = BenchmarkMode.allCases.filter { modeFilter == nil || $0.cliKey == modeFilter }
        for mode in modes {
            let result = await benchmarkController.runTimedBenchmark(mode: mode, durationSeconds: duration)
            print(String(
                format: "BENCH mode=%@ duration=%.2fs app_cpu=%.3f%% mem=%.2fMB callbacks=%d",
                result.mode.cliKey,
                result.durationSeconds,
                result.appCPUPercent,
                result.memoryMB,
                result.frameCallbacks
            ))
            fflush(stdout)
        }
    }
}
