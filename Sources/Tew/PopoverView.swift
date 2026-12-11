import SwiftUI
import TewCore

/// Dynamic Island-style menu bar preview.
/// Collapsed: a black capsule under the menu bar (pet · name · live KPM ·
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
    @State private var confirmResetCounter: Bool = false

    private var stats: KeystrokeSnapshot { coordinator.keystrokeSnapshot }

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
        .tint(TewTheme.accent)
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

            // Name + KPM area is one explicit button (no container tap gesture:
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
                                .fill(coordinator.uiPetState == .idle || coordinator.uiPetState == .sleeping
                                      ? TewTheme.textTertiary : TewTheme.textPrimary)
                                .frame(width: 5, height: 5)
                            Text(coordinator.uiPetState.displayName)
                                .font(.caption2)
                                .foregroundStyle(TewTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: 66, alignment: .leading)

                    Spacer(minLength: 2)

                    // Capsule preview shows live KPM only — one line, never wrapped.
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(stats.liveKPM.map { "\(Int(round($0)))" } ?? "—")
                            .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(stats.liveKPM != nil ? TewTheme.textPrimary : TewTheme.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text("KPM")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(TewTheme.textTertiary)
                            .lineLimit(1)
                    }
                    .frame(width: 78, alignment: .trailing)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Expand")

            Rectangle()
                .fill(TewTheme.creme.opacity(0.12))
                .frame(width: 1, height: 30)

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
                .strokeBorder(TewTheme.creme.opacity(0.16), lineWidth: 1)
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
                        .fill(TewTheme.creme.opacity(isActive ? 0.12 : 0.05))
                        .overlay(Circle().strokeBorder(TewTheme.creme.opacity(isActive ? 0.22 : 0.08), lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Expanded panel

    private var expandedPanel: some View {
        VStack(spacing: 12) {
            headerSection
            keystrokeCard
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
                .strokeBorder(TewTheme.creme.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.55), radius: 24, y: 10)
        .animation(.easeInOut(duration: 0.18), value: coordinator.preferences.agentTrackingEnabled)
    }

    // MARK: Header (Pet + Editable Name)

    private var headerSection: some View {
        HStack(spacing: 12) {
            TewTile(
                radius: 20,
                stroke: stats.liveKPM != nil ? TewTheme.creme.opacity(0.55) : TewTheme.cardStroke,
                strokeWidth: stats.liveKPM != nil ? 1.5 : 1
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
                        .tint(TewTheme.accent)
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
                        .fill(nameFieldFocused ? TewTheme.creme.opacity(0.10) : Color.clear)
                )

                HStack(spacing: 6) {
                    Circle()
                        .fill(coordinator.uiPetState == .idle || coordinator.uiPetState == .sleeping
                              ? TewTheme.textTertiary : TewTheme.textPrimary)
                        .frame(width: 7, height: 7)
                    Text(coordinator.uiPetState.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(TewTheme.textSecondary)
                }
                .padding(.horizontal, 7)

                if !inputMonitor.isCountingActive {
                    HStack(spacing: 6) {
                        Text(inputMonitor.mode == .needsRelaunch ? "Relaunch to start counting" : "Counting inactive")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TewTheme.textSecondary)
                        if inputMonitor.mode == .needsRelaunch {
                            Button("Relaunch") { inputMonitor.relaunchApp() }
                                .buttonStyle(.link)
                                .font(.caption2.weight(.semibold))
                                .tint(TewTheme.accent)
                        } else {
                            Button("Enable counting") { inputMonitor.requestInputMonitoring() }
                                .buttonStyle(.link)
                                .font(.caption2.weight(.semibold))
                                .tint(TewTheme.accent)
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
                    .background(Circle().fill(TewTheme.creme.opacity(0.07)))
                    .overlay(Circle().strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Collapse")
        }
    }

    // MARK: - Keystroke total hero

    private var keystrokeCard: some View {
        TewTile(radius: TewTheme.heroRadius) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("KEYSTROKES")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(TewTheme.textTertiary)
                        Text(stats.totalKeystrokes.formatted())
                            .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(TewTheme.textPrimary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(stats.liveKPM.map { "\(Int(round($0)))" } ?? "—")
                                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(stats.liveKPM != nil ? TewTheme.textPrimary : TewTheme.textTertiary)
                            Text("KPM")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Text(stats.countingActive ? "live rate" : "counting paused")
                            .font(.caption2)
                            .foregroundStyle(TewTheme.textTertiary)
                    }
                }

                Text(keystrokeStatusLine)
                    .font(.caption)
                    .foregroundStyle(TewTheme.textSecondary)

                resetCounterRow
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private var resetCounterRow: some View {
        if confirmResetCounter {
            HStack(spacing: 10) {
                Text("Erase all keystroke counts?")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TewTheme.textSecondary)
                Spacer()
                Button("Cancel") {
                    confirmResetCounter = false
                }
                .buttonStyle(.plain)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(TewTheme.textSecondary)
                Button("Reset", role: .destructive) {
                    coordinator.resetKeystrokeCounter()
                    confirmResetCounter = false
                }
                .buttonStyle(.plain)
                .font(.caption2.weight(.bold))
                .help("Reset the keystroke counter to zero")
            }
        } else {
            HStack {
                Spacer()
                Button {
                    confirmResetCounter = true
                } label: {
                    Label("Reset counter", systemImage: "arrow.counterclockwise")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(TewTheme.textTertiary)
                .help("Reset all keystroke counts to zero")
            }
        }
    }

    private var keystrokeStatusLine: String {
        if !stats.countingActive {
            return stats.hasAnyActivity
                ? "Counting paused — saved totals shown. Enable Input Monitoring to resume."
                : "Counting inactive — enable Input Monitoring to count keystrokes."
        }
        if stats.keystrokesToday == 0 {
            return "Counting is on — your keystrokes will appear here."
        }
        return "Today: \(stats.keystrokesToday.formatted()) · This session: \(stats.sessionKeystrokes.formatted())"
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
                title: "Burst KPM",
                value: stats.bestBurstKPM.map { "\(Int(round($0)))" } ?? "—",
                valueIsDim: stats.bestBurstKPM == nil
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
                ToggleRow(icon: "keyboard",
                          title: "Keystrokes in menu bar", isOn: $coordinator.preferences.showKeystrokeCountInMenuBar)
                Divider().overlay(TewTheme.creme.opacity(0.06))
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
                    .background(TewTheme.accent)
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
                .tint(TewTheme.accent)
        }
        .padding(.vertical, 3)
    }
}
