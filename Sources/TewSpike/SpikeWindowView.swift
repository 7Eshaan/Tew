import SwiftUI

struct SpikeWindowView: View {
    @ObservedObject var inputProbe: InputProbeController
    let benchmarkController: StatusBarBenchmarkController
    @State private var selectedMode: BenchmarkMode = .idle
    @State private var benchResults: [BenchmarkResult] = []
    @State private var isRunningBench: Bool = false
    @State private var displayInfo: String = ProcessMetrics.displaySummary()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tew — Step 0 Technical Spikes")
                    .font(.title2.bold())
                Spacer()
                Text(displayInfo)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            // Spike 1: Animation Cost
            GroupBox("1. Menu Bar Animation Cost (look at menu bar)") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Mode", selection: $selectedMode) {
                        ForEach(BenchmarkMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedMode) { _, newValue in
                        benchmarkController.setMode(newValue)
                    }

                    HStack {
                        Button(isRunningBench ? "Running 20s Suite..." : "Run 5s/Mode Benchmark") {
                            Task {
                                isRunningBench = true
                                var results: [BenchmarkResult] = []
                                for mode in BenchmarkMode.allCases {
                                    selectedMode = mode
                                    let r = await benchmarkController.runTimedBenchmark(mode: mode, durationSeconds: 5.0)
                                    results.append(r)
                                }
                                benchResults = results
                                isRunningBench = false
                            }
                        }
                        .disabled(isRunningBench)

                        Spacer()
                        Text("Note: WindowServer CPU is measured externally via top/ps.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if !benchResults.isEmpty {
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                            GridRow {
                                Text("Mode").bold()
                                Text("App CPU %").bold()
                                Text("Memory (MB)").bold()
                                Text("Callbacks").bold()
                            }
                            .font(.caption)

                            ForEach(benchResults, id: \.mode) { r in
                                GridRow {
                                    Text(r.mode.rawValue)
                                    Text(String(format: "%.2f%%", r.appCPUPercent))
                                    Text(String(format: "%.1f MB", r.memoryMB))
                                    Text("\(r.frameCallbacks)")
                                }
                                .font(.caption.monospacedDigit())
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(6)
            }

            // Spike 2: Permission-free reaction
            GroupBox("2. Permission-Free Reaction (CGEventSource.counterForEventType)") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 16) {
                        Text("keyDown counter: \(inputProbe.counterKeyDownCurrent) (+\(inputProbe.counterKeyDownDelta))")
                            .monospacedDigit()
                        Text("flagsChanged: +\(inputProbe.counterFlagsChangedDelta)")
                            .monospacedDigit()
                        Text(String(format: "idle: %.1fs", inputProbe.secondsSinceLastKeyDown))
                            .monospacedDigit()
                    }
                    .font(.callout)

                    HStack {
                        Button(inputProbe.isCounterPolling ? "Stop Counter Probe" : "Start Counter Probe") {
                            if inputProbe.isCounterPolling {
                                inputProbe.stopCounterProbe()
                            } else {
                                inputProbe.startCounterProbe()
                            }
                        }
                        Button("Sample Once") {
                            inputProbe.pollCounterOnce()
                        }
                        Spacer()
                        Text("NSEvent global monitor without permission: \(inputProbe.globalMonitorFiredWithoutPermission ? "FIRED" : "Not fired")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            // Spike 3: Input Monitoring CGEventTap
            GroupBox("3. Full Input (Listen-Only CGEventTap + TCC Lifecycle)") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Preflight:")
                            .bold()
                        Text(inputProbe.preflightGranted ? "GRANTED" : "NOT GRANTED")
                            .foregroundStyle(inputProbe.preflightGranted ? .green : .orange)
                            .bold()
                        Spacer()
                        Text("Tap events: \(inputProbe.tapEventCount) (last: \(inputProbe.lastCategory))")
                            .monospacedDigit()
                    }
                    .font(.callout)

                    Text("State: \(inputProbe.permissionState.rawValue)")
                        .font(.caption.bold())
                    Text(inputProbe.lastDiagnosticNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        Button("Request Input Monitoring") {
                            inputProbe.requestInputMonitoring()
                        }
                        Button("Open System Settings") {
                            inputProbe.openInputMonitoringSettings()
                        }
                        Button("Refresh") {
                            inputProbe.refreshPreflight()
                        }
                        Button("Relaunch App") {
                            inputProbe.relaunchApp()
                        }
                    }
                }
                .padding(6)
            }
        }
        .padding(16)
        .frame(width: 680)
        .onAppear {
            displayInfo = ProcessMetrics.displaySummary()
            inputProbe.startCounterProbe()
        }
    }
}
