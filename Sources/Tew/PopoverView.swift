import SwiftUI
import TewCore

struct PopoverView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    var onShareDay: () -> Void
    var onOpenSettings: () -> Void
    var onQuit: () -> Void

    @FocusState private var nameFieldFocused: Bool

    private var stats: TypingStatsSnapshot { coordinator.statsSnapshot }

    var body: some View {
        VStack(spacing: 12) {
            headerSection
            wpmCard
            summaryMetricsRow

            if coordinator.preferences.agentTrackingEnabled {
                agentStatusCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            togglesSection
            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 344)
        .animation(.easeInOut(duration: 0.18), value: coordinator.preferences.agentTrackingEnabled)
    }

    // MARK: - Header (Pet + Editable Name)

    private var headerSection: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.quaternary, lineWidth: 1)
                    )

                PetLayerCanvasView(
                    coordinator: coordinator,
                    style: .fullColor,
                    forcedDarkAppearance: nil,
                    onTap: { coordinator.triggerPetted() }
                )
                .padding(4)
            }
            .frame(width: 86, height: 68)
            .help("Click to pet \(coordinator.preferences.petName)")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(.plain)
                        .font(.headline)
                        .focused($nameFieldFocused)
                        .onSubmit {
                            let trimmed = coordinator.preferences.petName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                coordinator.preferences.petName = "Tew"
                            } else {
                                coordinator.preferences.petName = String(trimmed.prefix(24))
                            }
                            nameFieldFocused = false
                        }
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(nameFieldFocused ? Color(nsColor: .textBackgroundColor) : Color.clear)
                )

                HStack(spacing: 6) {
                    Circle()
                        .fill(stateAccentColor)
                        .frame(width: 7, height: 7)
                    Text(coordinator.snapshot.state.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)

                if !inputMonitor.hasPermission {
                    HStack(spacing: 6) {
                        Text(inputMonitor.mode == .needsRelaunch ? "Relaunch for stats" : "Counter mode")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                        if inputMonitor.mode == .needsRelaunch {
                            Button("Relaunch") { inputMonitor.relaunchApp() }
                                .buttonStyle(.link)
                                .font(.caption2)
                        } else {
                            Button("Enable stats") { inputMonitor.requestInputMonitoring() }
                                .buttonStyle(.link)
                                .font(.caption2)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Live WPM + Window Averages + Sparkline

    private var wpmCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                if let live = stats.liveWPM {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Int(round(live)))")
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                        Text("WPM live")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if stats.hasAnyActivity {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("Resting")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text("· ready to type")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quiet keyboard")
                            .font(.subheadline.weight(.semibold))
                        Text(inputMonitor.hasPermission
                             ? "Type anywhere to see your rhythm."
                             : "Pet reacts now; enable Input Monitoring for WPM.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()
            }

            SparklineView(values: stats.sparkline)
                .frame(height: 32)

            HStack(spacing: 6) {
                ForEach(TimeWindow.allCases) { window in
                    let isSelected = coordinator.selectedSparklineWindow == window
                    let avg = stats.average(for: window)
                    Button {
                        coordinator.selectedSparklineWindow = window
                    } label: {
                        VStack(spacing: 1) {
                            Text(window.rawValue)
                                .font(.caption2)
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            Text(avg.map { "\(Int(round($0)))" } ?? "—")
                                .font(.caption.monospacedDigit().weight(.semibold))
                                .foregroundStyle(avg == nil ? .tertiary : .primary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.quaternary, lineWidth: 1)
                )
        )
    }

    // MARK: - Keystrokes Today / Best Burst / Streak

    private var summaryMetricsRow: some View {
        HStack(spacing: 8) {
            MetricTile(
                title: "Today",
                value: stats.keystrokesToday > 0 ? stats.keystrokesToday.formatted() : "Fresh",
                subtitle: stats.keystrokesToday > 0 ? "keys" : "no keys yet",
                isEmpty: stats.keystrokesToday == 0
            )
            MetricTile(
                title: "Best Burst",
                value: stats.bestBurstWPM.map { "\(Int(round($0)))" } ?? "—",
                subtitle: stats.bestBurstWPM != nil ? "peak wpm" : "waiting",
                isEmpty: stats.bestBurstWPM == nil
            )
            MetricTile(
                title: "Streak",
                value: stats.currentStreakDays > 0 ? "\(stats.currentStreakDays)d" : "New",
                subtitle: stats.currentStreakDays == 1 ? "day" : (stats.currentStreakDays > 1 ? "days" : "start today"),
                isEmpty: stats.currentStreakDays == 0
            )
        }
    }

    // MARK: - AI Agent Card (only when enabled)

    private var agentStatusCard: some View {
        let agentSnap = coordinator.agentSnapshot
        let now = Date().timeIntervalSince1970

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(agentDotColor(agentSnap.overallState))
                    .frame(width: 8, height: 8)

                Text("AI Agents · \(agentSnap.overallState.displayName)")
                    .font(.caption.weight(.semibold))

                Spacer()

                if agentSnap.totalAgentSecondsToday >= 1.0 {
                    Text("\(formatDuration(agentSnap.totalAgentSecondsToday)) today")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if coordinator.installedAgentHooks.isEmpty {
                    Button("Set up hooks…", action: onOpenSettings)
                        .buttonStyle(.link)
                        .font(.caption2)
                } else {
                    Text("Ready")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            if !agentSnap.activeSessions.isEmpty {
                ForEach(agentSnap.activeSessions.prefix(2)) { session in
                    HStack(spacing: 6) {
                        Text(session.provider.displayName)
                            .font(.caption2.weight(.medium))
                        Text("· \(session.state.displayName)")
                            .font(.caption2)
                            .foregroundStyle(session.state == .needsYou ? .orange : .secondary)
                        Spacer()
                        Text(formatDuration(session.elapsedSeconds(at: now)))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(.quaternary, lineWidth: 1)
                )
        )
    }

    private func agentDotColor(_ state: AgentLifecycleState) -> Color {
        switch state {
        case .working: .blue
        case .needsYou: .orange
        case .done: .green
        case .idle: .secondary.opacity(0.6)
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%dh %02dm", h, m) }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Toggles

    private var togglesSection: some View {
        VStack(spacing: 6) {
            ToggleRow(
                icon: "gauge.with.dots.needle.33percent",
                title: "WPM in menu bar",
                isOn: $coordinator.preferences.showWPMInMenuBar
            )
            ToggleRow(
                icon: "speaker.wave.2",
                title: "Typing sounds",
                isOn: $coordinator.preferences.typingSoundsEnabled
            )
            ToggleRow(
                icon: "cpu",
                title: "AI agent tracking",
                isOn: $coordinator.preferences.agentTrackingEnabled
            )
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            Button(action: onShareDay) {
                Label("Share my day", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button("Settings…", action: onOpenSettings)
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button("Quit", action: onQuit)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var stateAccentColor: Color {
        switch coordinator.snapshot.state {
        case .sleeping: .indigo
        case .waking: .teal
        case .idle: .secondary
        case .tappingSlow: .green
        case .tappingFast: .orange
        case .frenzy: .red
        case .winded: .purple
        case .petted: .pink
        case .newPersonalBest, .agentDone: .yellow
        case .agentWorking: .blue
        case .agentNeedsYou: .orange
        }
    }
}

private struct SparklineView: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let maxVal = max(values.max() ?? 0, 20.0)
            let hasValues = values.contains(where: { $0 > 0 })

            if !hasValues {
                ZStack {
                    Path { p in
                        let y = geo.size.height * 0.65
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
            } else {
                let points = normalizedPoints(size: geo.size, maxVal: maxVal)
                ZStack {
                    Path { path in
                        guard let first = points.first, let last = points.last else { return }
                        path.move(to: CGPoint(x: first.x, y: geo.size.height))
                        path.addLine(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                        path.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.25), Color.accentColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { path in
                        guard let first = points.first else { return }
                        path.move(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func normalizedPoints(size: CGSize, maxVal: Double) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let stepX = size.width / CGFloat(values.count - 1)
        let padY: CGFloat = 3
        let usableH = max(4, size.height - padY * 2)
        return values.enumerated().map { idx, val in
            let norm = min(1.0, max(0.0, val / maxVal))
            let x = CGFloat(idx) * stepX
            let y = size.height - padY - CGFloat(norm) * usableH
            return CGPoint(x: x, y: y)
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let subtitle: String
    let isEmpty: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(isEmpty ? .secondary : .primary)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.quaternary, lineWidth: 1)
                )
        )
    }
}

private struct ToggleRow: View {
    let icon: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
                .font(.callout)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 4)
    }
}
