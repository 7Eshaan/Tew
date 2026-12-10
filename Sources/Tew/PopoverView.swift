import SwiftUI
import TewCore

/// Dynamic Island-style menu bar preview.
/// Collapsed: a black capsule under the menu bar (pet · name · live WPM ·
/// quick toggles). Expanded: springs open into the full control panel.
/// Monochrome throughout — colour belongs to the pet artwork only.
struct PopoverView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @Binding var isExpanded: Bool
    var onContentHeightChanged: ((CGFloat) -> Void)? = nil
    var onShareDay: () -> Void
    var onOpenSettings: () -> Void
    var onQuit: () -> Void

    @FocusState private var nameFieldFocused: Bool

    private var stats: TypingStatsSnapshot { coordinator.statsSnapshot }

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded {
                expandedPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else {
                capsule
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: 392, alignment: .top)
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 20)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            onContentHeightChanged?(newHeight)
        }
        // Stretch to the fixed island window, content pinned to the top.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .animation(.spring(response: 0.48, dampingFraction: 0.84), value: isExpanded)
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
            isExpanded.toggle()
        }
    }

    // MARK: - Collapsed capsule

    private var capsule: some View {
        HStack(spacing: 8) {
            PetLayerCanvasView(
                coordinator: coordinator,
                style: .fullColor,
                forcedDarkAppearance: true,
                onTap: { coordinator.triggerPetted() }
            )
            .frame(width: 52, height: 38)
            .help("Click to pet \(coordinator.preferences.petName)")

            // Name + WPM area is one explicit button (no container tap gesture:
            // a gesture on the capsule fired alongside the icon buttons and
            // double-toggled the expand state).
            Button(action: toggleExpanded) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(coordinator.preferences.petName)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(TewTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(coordinator.snapshot.state == .idle || coordinator.snapshot.state == .sleeping
                                      ? TewTheme.textTertiary : TewTheme.textPrimary)
                                .frame(width: 5, height: 5)
                            Text(coordinator.snapshot.state.displayName)
                                .font(.caption2)
                                .foregroundStyle(TewTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: 66, alignment: .leading)

                    Spacer(minLength: 2)

                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(stats.liveWPM.map { "\(Int(round($0)))" } ?? "—")
                                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(stats.liveWPM != nil ? TewTheme.textPrimary : TewTheme.textTertiary)
                            Text("WPM")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        SparklineView(values: stats.sparkline)
                            .frame(width: 52, height: 13)
                    }
                    .frame(width: 58, alignment: .trailing)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Expand")

            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(width: 1, height: 30)

            capsuleIconButton(
                systemImage: coordinator.preferences.typingSoundsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                isActive: coordinator.preferences.typingSoundsEnabled,
                help: "Typing sounds"
            ) {
                coordinator.preferences.typingSoundsEnabled.toggle()
            }
            capsuleIconButton(
                systemImage: "cpu",
                isActive: coordinator.preferences.agentTrackingEnabled,
                help: "AI agent tracking"
            ) {
                coordinator.preferences.agentTrackingEnabled.toggle()
            }
            capsuleIconButton(systemImage: "square.and.arrow.up", isActive: false, help: "Share my day") {
                onShareDay()
            }
            capsuleIconButton(systemImage: "chevron.down", isActive: false, help: "Expand") {
                toggleExpanded()
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 368, height: 62)
        .background(
            RoundedRectangle(cornerRadius: 31, style: .continuous)
                .fill(Color(red: 0.04, green: 0.04, blue: 0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 31, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.55), radius: 20, y: 8)
    }

    private func capsuleIconButton(systemImage: String, isActive: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? TewTheme.textPrimary : TewTheme.textTertiary)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(Color.white.opacity(isActive ? 0.12 : 0.05))
                        .overlay(Circle().strokeBorder(Color.white.opacity(isActive ? 0.22 : 0.08), lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Expanded panel

    private var expandedPanel: some View {
        VStack(spacing: 12) {
            headerSection
            wpmCard
            windowTilesRow
            summaryMetricsRow

            if coordinator.preferences.agentTrackingEnabled {
                agentStatusCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            togglesSection
            footerSection
        }
        .padding(14)
        .frame(width: 372)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(red: 0.03, green: 0.03, blue: 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.55), radius: 24, y: 10)
        .animation(.easeInOut(duration: 0.18), value: coordinator.preferences.agentTrackingEnabled)
    }

    // MARK: Header (Pet + Editable Name)

    private var headerSection: some View {
        HStack(spacing: 12) {
            TewTile(
                radius: 20,
                stroke: stats.liveWPM != nil ? Color.white.opacity(0.55) : TewTheme.cardStroke,
                strokeWidth: stats.liveWPM != nil ? 1.5 : 1
            ) {
                PetLayerCanvasView(
                    coordinator: coordinator,
                    style: .fullColor,
                    forcedDarkAppearance: true,
                    onTap: { coordinator.triggerPetted() }
                )
                .padding(5)
            }
            .frame(width: 86, height: 70)
            .help("Click to pet \(coordinator.preferences.petName)")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                        .tint(.white)
                        .focused($nameFieldFocused)
                        .onSubmit {
                            let trimmed = coordinator.preferences.petName.trimmingCharacters(in: .whitespacesAndNewlines)
                            coordinator.preferences.petName = trimmed.isEmpty ? "Tew" : String(trimmed.prefix(24))
                            nameFieldFocused = false
                        }
                    Image(systemName: "pencil")
                        .font(.caption2)
                        .foregroundStyle(TewTheme.textTertiary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(nameFieldFocused ? Color.white.opacity(0.10) : Color.clear)
                )

                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.snapshot.state == .idle || coordinator.snapshot.state == .sleeping
                              ? TewTheme.textTertiary : TewTheme.textPrimary)
                        .frame(width: 7, height: 7)
                    Text(coordinator.snapshot.state.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(TewTheme.textSecondary)
                }
                .padding(.horizontal, 7)

                if !inputMonitor.hasPermission {
                    HStack(spacing: 6) {
                        Text(inputMonitor.mode == .needsRelaunch ? "Relaunch for stats" : "Counter mode")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TewTheme.textSecondary)
                        if inputMonitor.mode == .needsRelaunch {
                            Button("Relaunch") { inputMonitor.relaunchApp() }
                                .buttonStyle(.link)
                                .font(.caption2.weight(.semibold))
                                .tint(.white)
                        } else {
                            Button("Enable stats") { inputMonitor.requestInputMonitoring() }
                                .buttonStyle(.link)
                                .font(.caption2.weight(.semibold))
                                .tint(.white)
                        }
                    }
                    .padding(.horizontal, 7)
                }
            }
            Spacer(minLength: 0)

            Button(action: toggleExpanded) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(TewTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Collapse")
        }
    }

    // MARK: - Live WPM hero + sparkline

    private var wpmCard: some View {
        TewTile(radius: TewTheme.heroRadius) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    if let live = stats.liveWPM {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(Int(round(live)))")
                                .font(.system(size: 40, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("WPM live")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TewTheme.textSecondary)
                        }
                    } else if stats.hasAnyActivity {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("Resting")
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("· ready to type")
                                .font(.caption)
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Quiet keyboard")
                                .font(.system(size: 16, weight: .semibold, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text(inputMonitor.hasPermission
                                 ? "Type anywhere to see your rhythm."
                                 : "Pet reacts now; enable Input Monitoring for WPM.")
                                .font(.caption2)
                                .foregroundStyle(TewTheme.textSecondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "keyboard")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(TewTheme.textTertiary)
                }

                SparklineView(values: stats.sparkline)
                    .frame(height: 34)
            }
            .padding(14)
        }
    }

    // MARK: - Time-window tiles

    private var windowTilesRow: some View {
        HStack(spacing: 8) {
            ForEach(TimeWindow.allCases) { window in
                let isSelected = coordinator.selectedSparklineWindow == window
                let avg = stats.average(for: window)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        coordinator.selectedSparklineWindow = window
                    }
                } label: {
                    TewGridTile(isSelected: isSelected) {
                        VStack(spacing: 2) {
                            Text(avg.map { "\(Int(round($0)))" } ?? "—")
                                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(avg == nil ? TewTheme.textTertiary : TewTheme.textPrimary)
                            Text(window.rawValue)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                        }
                        .padding(.top, isSelected ? 18 : 9)
                        .padding(.bottom, 9)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Keystrokes Today / Best Burst / Streak tiles

    private var summaryMetricsRow: some View {
        HStack(spacing: 8) {
            metricTile(
                icon: "keyboard",
                title: "Today",
                value: stats.keystrokesToday > 0 ? stats.keystrokesToday.formatted() : "Fresh",
                valueIsDim: stats.keystrokesToday == 0
            )
            metricTile(
                icon: "bolt.fill",
                title: "Best Burst",
                value: stats.bestBurstWPM.map { "\(Int(round($0)))" } ?? "—",
                valueIsDim: stats.bestBurstWPM == nil
            )
            metricTile(
                icon: "flame.fill",
                title: "Streak",
                value: stats.currentStreakDays > 0 ? "\(stats.currentStreakDays)d" : "New",
                valueIsDim: stats.currentStreakDays == 0
            )
        }
    }

    private func metricTile(icon: String, title: String, value: String, valueIsDim: Bool) -> some View {
        TewTile {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(TewTheme.textSecondary)
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(TewTheme.textSecondary)
                }
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(valueIsDim ? TewTheme.textSecondary : TewTheme.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
    }

    // MARK: - AI Agent Card (only when enabled)

    private var agentStatusCard: some View {
        let agentSnap = coordinator.agentSnapshot
        let now = Date().timeIntervalSince1970

        return TewTile {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(agentSnap.overallState == .idle ? TewTheme.textTertiary : TewTheme.textPrimary)
                        .frame(width: 8, height: 8)

                    Text("AI Agents · \(agentSnap.overallState.displayName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TewTheme.textPrimary)

                    Spacer()

                    if agentSnap.totalAgentSecondsToday >= 1.0 {
                        Text("\(formatDuration(agentSnap.totalAgentSecondsToday)) today")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TewTheme.textSecondary)
                    } else if coordinator.installedAgentHooks.isEmpty {
                        Button("Set up hooks…", action: onOpenSettings)
                            .buttonStyle(.plain)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TewTheme.textPrimary)
                            .underline()
                    } else {
                        Text("Ready")
                            .font(.caption2)
                            .foregroundStyle(TewTheme.textTertiary)
                    }
                }

                if !agentSnap.activeSessions.isEmpty {
                    ForEach(agentSnap.activeSessions.prefix(2)) { session in
                        HStack(spacing: 6) {
                            Text(session.provider.displayName)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("· \(session.state.displayName)")
                                .font(.caption2)
                                .foregroundStyle(TewTheme.textSecondary)
                            Spacer()
                            Text(formatDuration(session.elapsedSeconds(at: now)))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(TewTheme.textSecondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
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

    // MARK: - Toggles (monochrome icon chips)

    private var togglesSection: some View {
        TewTile {
            VStack(spacing: 2) {
                ToggleRow(icon: "gauge.with.dots.needle.33percent",
                          title: "WPM in menu bar", isOn: $coordinator.preferences.showWPMInMenuBar)
                Divider().overlay(Color.white.opacity(0.06))
                ToggleRow(icon: "speaker.wave.2.fill",
                          title: "Typing sounds", isOn: $coordinator.preferences.typingSoundsEnabled)
                Divider().overlay(Color.white.opacity(0.06))
                ToggleRow(icon: "cpu",
                          title: "AI agent tracking", isOn: $coordinator.preferences.agentTrackingEnabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            Button(action: onShareDay) {
                Label("Share my day", systemImage: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button("Settings…", action: onOpenSettings)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(TewTheme.cardFillStrong))
                .buttonStyle(.plain)

            Button("Quit", action: onQuit)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(TewTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .buttonStyle(.plain)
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
                    .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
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
                    .fill(Color.white.opacity(0.12))

                    Path { path in
                        guard let first = points.first else { return }
                        path.move(to: first)
                        for pt in points.dropFirst() {
                            path.addLine(to: pt)
                        }
                    }
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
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

private struct ToggleRow: View {
    let icon: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            TewIconChip(systemImage: icon, isActive: isOn, size: 32)
            Text(title)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.white)
        }
        .padding(.vertical, 3)
    }
}
