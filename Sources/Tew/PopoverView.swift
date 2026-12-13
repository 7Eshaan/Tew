import SwiftUI
import TewCore

/// Fluid Dynamic Island menu bar preview.
/// Collapsed: true concave-shoulder black island fused flush to the menu bar,
/// automatically adapting its readout to live context (Typing rhythm -> Active AI Agent -> Idle today).
/// Clicking the island springs smoothly into the full editorial panel.
struct PopoverView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var loginService: LaunchAtLoginService
    @Binding var isExpanded: Bool
    var onContentHeightChanged: ((CGFloat) -> Void)? = nil
    var onShareDay: () -> Void
    var onOpenAgentSettings: () -> Void = {}
    var onOpenSettings: () -> Void
    var onQuit: () -> Void

    @FocusState private var nameFieldFocused: Bool

    private var stats: KeystrokeSnapshot { coordinator.keystrokeSnapshot }

    private var isActivelyTyping: Bool {
        coordinator.uiLiveKPM > 0 || [.tappingSlow, .tappingFast, .frenzy, .winded].contains(coordinator.uiPetState)
    }

    private var hasActiveAgent: Bool {
        coordinator.preferences.agentTrackingEnabled && coordinator.agentSnapshot.overallState != .idle
    }

    private var unhookedDetectedProviders: [AgentProvider] {
        coordinator.detectedAgentProviders.filter { !coordinator.installedAgentHooks.contains($0) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded {
                expandedPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else {
                collapsedIsland
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: 392, alignment: .top)
        .padding(.horizontal, 10)
        // Collapsed island melts flush out of the menu bar (0pt top gap);
        // expanded panel floats cleanly below the menu bar.
        .padding(.top, isExpanded ? 10 : 0)
        .padding(.bottom, 20)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { newHeight in
            onContentHeightChanged?(newHeight)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
        .animation(.spring(response: 0.44, dampingFraction: 0.84), value: isExpanded)
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
            isExpanded.toggle()
        }
    }

    // MARK: - Collapsed Dynamic Island (Context-Aware)

    private var collapsedIsland: some View {
        HStack(spacing: 8) {
            PetLayerCanvasView(
                coordinator: coordinator,
                style: .fullColor,
                forcedDarkAppearance: true,
                onTap: { coordinator.triggerPetted() }
            )
            .frame(width: 40, height: 28)
            .help("Click to pet \(coordinator.preferences.petName)")

            Button(action: toggleExpanded) {
                HStack(spacing: 8) {
                    if hasActiveAgent {
                        collapsedAgentReadout
                    } else if isActivelyTyping {
                        collapsedTypingReadout
                    } else {
                        collapsedIdleReadout
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Expand panel")
        }
        .padding(.leading, 22)
        .padding(.trailing, 24)
        .frame(width: 242, height: 46)
        .background(
            DynamicIslandShape()
                .fill(Color(red: 0.03, green: 0.03, blue: 0.035))
        )
        .clipShape(DynamicIslandShape())
    }

    @ViewBuilder
    private var collapsedTypingReadout: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(coordinator.preferences.petName)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
                .lineLimit(1)
            HStack(spacing: 4) {
                Circle()
                    .fill(TewTheme.accent)
                    .frame(width: 5, height: 5)
                Text(coordinator.uiPetState.displayName)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(TewTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .layoutPriority(1)

        Spacer(minLength: 2)

        MiniEqualizerView(bars: Array(coordinator.rhythmBars.suffix(5)))
            .frame(width: 22, height: 15)

        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text("\(stats.liveKPM.map { Int(round($0)) } ?? coordinator.uiLiveKPM)")
                .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(TewTheme.textPrimary)
                .lineLimit(1)
            Text("KPM")
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(TewTheme.textTertiary)
        }
    }

    @ViewBuilder
    private var collapsedAgentReadout: some View {
        let snap = coordinator.agentSnapshot
        let isNeedsYou = snap.overallState == .needsYou
        let dotColor: Color = isNeedsYou ? TewTheme.amberAlert : (snap.overallState == .working ? TewTheme.mintLive : TewTheme.accent)
        let titleText = snap.activeSessions.count == 1
            ? snap.activeSessions[0].provider.displayName
            : "AI Agents"

        VStack(alignment: .leading, spacing: 1) {
            Text(titleText)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
                .lineLimit(1)
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5.5, height: 5.5)
                Text(snap.overallState.displayName)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isNeedsYou ? TewTheme.amberAlert : TewTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .layoutPriority(1)

        Spacer(minLength: 4)

        if let first = snap.activeSessions.first {
            Text(formatDuration(first.elapsedSeconds(at: Date().timeIntervalSince1970)))
                .font(.system(size: 13.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isNeedsYou ? TewTheme.amberAlert : TewTheme.textPrimary)
                .lineLimit(1)
        } else {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(TewTheme.accent)
        }
    }

    @ViewBuilder
    private var collapsedIdleReadout: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(coordinator.preferences.petName)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
                .lineLimit(1)
            HStack(spacing: 4) {
                Circle()
                    .fill(coordinator.uiPetState == .sleeping ? TewTheme.textTertiary : TewTheme.textSecondary)
                    .frame(width: 5, height: 5)
                Text(coordinator.uiPetState.displayName)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(TewTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .layoutPriority(1)

        Spacer(minLength: 4)

        VStack(alignment: .trailing, spacing: 0) {
            Text(stats.keystrokesToday > 0 ? stats.keystrokesToday.formatted() : "—")
                .font(.system(size: 14.5, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(stats.keystrokesToday > 0 ? TewTheme.textPrimary : TewTheme.textTertiary)
                .lineLimit(1)
            Text("TODAY")
                .font(.system(size: 7, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(TewTheme.textTertiary)
        }
    }

    // MARK: - Expanded Panel

    private var expandedPanel: some View {
        VStack(spacing: 11) {
            headerSection
            keystrokeHeroCard
            summaryMetricsRow

            if coordinator.preferences.agentTrackingEnabled {
                agentStatusCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if !unhookedDetectedProviders.isEmpty {
                detectedAgentsBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            togglesSection
            footerSection
        }
        .padding(14)
        .frame(width: 372)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(red: 0.03, green: 0.03, blue: 0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.58), radius: 26, y: 12)
        .animation(.easeInOut(duration: 0.18), value: coordinator.preferences.agentTrackingEnabled)
    }

    // MARK: Header (Pet + Editable Name)

    private var headerSection: some View {
        HStack(spacing: 12) {
            let heroStroke: Color = hasActiveAgent
                ? (coordinator.agentSnapshot.overallState == .needsYou ? TewTheme.amberAlert.opacity(0.75) : TewTheme.mintLive.opacity(0.55))
                : (isActivelyTyping ? TewTheme.accent.opacity(0.6) : TewTheme.cardStroke)

            TewTile(
                radius: 18,
                stroke: heroStroke,
                strokeWidth: (hasActiveAgent || isActivelyTyping) ? 1.5 : 1
            ) {
                PetLayerCanvasView(
                    coordinator: coordinator,
                    style: .fullColor,
                    forcedDarkAppearance: true,
                    onTap: { coordinator.triggerPetted() }
                )
                .padding(5)
            }
            .frame(width: 86, height: 68)
            .help("Click to pet \(coordinator.preferences.petName)")

            VStack(alignment: .leading, spacing: 4) {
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
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(nameFieldFocused ? Color.white.opacity(0.09) : Color.clear)
                )

                HStack(spacing: 6) {
                    Circle()
                        .fill(stateDotColor)
                        .frame(width: 6.5, height: 6.5)
                    Text(coordinator.uiPetState.displayName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(TewTheme.textSecondary)
                }
                .padding(.horizontal, 6)

                if !inputMonitor.isCountingActive {
                    HStack(spacing: 6) {
                        Text(inputMonitor.mode == .needsRelaunch ? "Relaunch to count" : "Counting paused")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(TewTheme.textTertiary)
                        if inputMonitor.mode == .needsRelaunch {
                            Button("Relaunch") { inputMonitor.relaunchApp() }
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.accent)
                        } else {
                            Button("Enable") { inputMonitor.requestInputMonitoring() }
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.accent)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }

            Spacer(minLength: 0)

            Button(action: toggleExpanded) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(TewTheme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.11), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("Collapse to island")
        }
    }

    private var stateDotColor: Color {
        switch coordinator.uiPetState {
        case .idle, .sleeping:
            return TewTheme.textTertiary
        case .agentNeedsYou:
            return TewTheme.amberAlert
        case .agentWorking:
            return TewTheme.mintLive
        default:
            return TewTheme.accent
        }
    }

    // MARK: - Keystroke & Rhythm Hero

    private var keystrokeHeroCard: some View {
        TewTile(radius: TewTheme.heroRadius) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        TewSectionLabel("Keystrokes")
                        Text(stats.totalKeystrokes.formatted())
                            .font(.system(size: 33, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(TewTheme.textPrimary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(stats.liveKPM.map { "\(Int(round($0)))" } ?? "—")
                                .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(stats.liveKPM != nil ? TewTheme.textPrimary : TewTheme.textTertiary)
                            Text("KPM")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Text(stats.countingActive ? "live rate" : "paused")
                            .font(.caption2)
                            .foregroundStyle(TewTheme.textTertiary)
                    }
                }

                // Live 20-bar typing cadence visualizer (in-memory only, zero persistence)
                TypingRhythmGraph(bars: coordinator.rhythmBars)
                    .frame(height: 24)

                Text(keystrokeStatusLine)
                    .font(.caption2)
                    .foregroundStyle(TewTheme.textSecondary)
            }
            .padding(14)
        }
    }

    private var keystrokeStatusLine: String {
        if !stats.countingActive {
            return stats.hasAnyActivity
                ? "Saved totals shown — enable Input Monitoring to resume counting."
                : "Pet reacts out of the box · enable Input Monitoring for exact counts."
        }
        if stats.keystrokesToday == 0 {
            return "Counting active — your keystrokes will appear here."
        }
        return "Today: \(stats.keystrokesToday.formatted()) · This session: \(stats.sessionKeystrokes.formatted())"
    }

    // MARK: - Today / Best Burst / Streak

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
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(TewTheme.textTertiary)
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

    // MARK: - AI Agent Card & Auto-Detect Discovery Banner

    private var detectedAgentsBanner: some View {
        let names = unhookedDetectedProviders.prefix(2).map(\.displayName).joined(separator: " & ")
        let suffix = unhookedDetectedProviders.count > 2 ? " +\(unhookedDetectedProviders.count - 2)" : ""

        return Button(action: onOpenAgentSettings) {
            TewTile(stroke: TewTheme.accent.opacity(0.28)) {
                HStack(spacing: 9) {
                    TewIconChip(systemImage: "sparkles", isActive: true, activeColor: TewTheme.accent, size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Detected \(names)\(suffix)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(TewTheme.textPrimary)
                            .lineLimit(1)
                        Text("Watch \(coordinator.preferences.petName) code & wave when agents need you")
                            .font(.caption2)
                            .foregroundStyle(TewTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(TewTheme.accent)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
            }
        }
        .buttonStyle(.plain)
    }

    private var agentStatusCard: some View {
        let agentSnap = coordinator.agentSnapshot
        let now = Date().timeIntervalSince1970
        let isNeedsYou = agentSnap.overallState == .needsYou
        let dotColor: Color = isNeedsYou
            ? TewTheme.amberAlert
            : (agentSnap.overallState == .working ? TewTheme.mintLive : TewTheme.textTertiary)

        return TewTile(stroke: isNeedsYou ? TewTheme.amberAlert.opacity(0.55) : TewTheme.cardStroke) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7.5, height: 7.5)

                    Text("AI Agents · \(agentSnap.overallState.displayName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isNeedsYou ? TewTheme.amberAlert : TewTheme.textPrimary)

                    Spacer()

                    if agentSnap.totalAgentSecondsToday >= 1.0 {
                        Text("\(formatDuration(agentSnap.totalAgentSecondsToday)) today")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TewTheme.textSecondary)
                    } else if coordinator.installedAgentHooks.isEmpty {
                        Button("Set up hooks…", action: onOpenAgentSettings)
                            .buttonStyle(.plain)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TewTheme.accent)
                    } else {
                        Text("Ready")
                            .font(.caption2)
                            .foregroundStyle(TewTheme.textTertiary)
                    }
                }

                if !agentSnap.activeSessions.isEmpty {
                    ForEach(agentSnap.activeSessions.prefix(3)) { session in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(TewTheme.providerColor(for: session.provider))
                                .frame(width: 5.5, height: 5.5)
                            Text(session.provider.displayName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("· \(session.state.displayName)")
                                .font(.caption2)
                                .foregroundStyle(session.state == .needsYou ? TewTheme.amberAlert : TewTheme.textSecondary)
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

    // MARK: - Toggles

    private var togglesSection: some View {
        TewTile {
            VStack(spacing: 2) {
                ToggleRow(icon: "keyboard",
                          title: "Keystrokes in menu bar",
                          isOn: $coordinator.preferences.showKeystrokeCountInMenuBar)
                Divider().overlay(Color.white.opacity(0.06))
                ToggleRow(icon: "cpu",
                          title: "AI agent tracking",
                          isOn: $coordinator.preferences.agentTrackingEnabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
    }

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            Button(action: onShareDay) {
                Label("Share my day", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(TewPrimaryButtonStyle())

            Button("Settings…", action: onOpenSettings)
                .buttonStyle(TewSecondaryButtonStyle())

            Button("Quit", action: onQuit)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(TewTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .buttonStyle(.plain)
        }
    }
}

/// True concave-shoulder Dynamic Island silhouette fused flush to the macOS menu bar.
/// Top-left and top-right flare smoothly outward along `y = 0` via inverse quadratic curves
/// so the island visually melts straight out of the menu bar edge.
private struct DynamicIslandShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let shoulder: CGFloat = 12
        let bottomRadius: CGFloat = 20

        var path = Path()
        // Top-left concave flare from menu bar
        path.move(to: CGPoint(x: 0, y: 0))
        path.addQuadCurve(
            to: CGPoint(x: shoulder, y: shoulder),
            control: CGPoint(x: shoulder, y: 0)
        )
        // Left side down to rounded bottom-left corner
        path.addLine(to: CGPoint(x: shoulder, y: h - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: shoulder + bottomRadius, y: h),
            control: CGPoint(x: shoulder, y: h)
        )
        // Flat bottom edge
        path.addLine(to: CGPoint(x: w - shoulder - bottomRadius, y: h))
        // Rounded bottom-right corner
        path.addQuadCurve(
            to: CGPoint(x: w - shoulder, y: h - bottomRadius),
            control: CGPoint(x: w - shoulder, y: h)
        )
        // Right side up into top-right concave flare
        path.addLine(to: CGPoint(x: w - shoulder, y: shoulder))
        path.addQuadCurve(
            to: CGPoint(x: w, y: 0),
            control: CGPoint(x: w - shoulder, y: 0)
        )
        path.closeSubpath()
        return path
    }
}

/// Compact 5-bar equalizer shown in the collapsed island while typing.
private struct MiniEqualizerView: View {
    let bars: [Double]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<5, id: \.self) { idx in
                let value = idx < bars.count ? bars[idx] : 0
                Capsule()
                    .fill(value > 0.05 ? TewTheme.accent : Color.white.opacity(0.18))
                    .frame(width: 2.5, height: max(3, CGFloat(value) * 14))
                    .animation(.easeOut(duration: 0.14), value: value)
            }
        }
    }
}

/// Smooth 20-bar typing cadence visualizer for the expanded hero card.
private struct TypingRhythmGraph: View {
    let bars: [Double]

    var body: some View {
        GeometryReader { geo in
            let count = max(1, bars.count)
            let spacing: CGFloat = 3
            let barW = max(3, (geo.size.width - CGFloat(count - 1) * spacing) / CGFloat(count))
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<count, id: \.self) { idx in
                    let val = bars[idx]
                    let isRecent = idx >= count - 4
                    let fill: Color = val > 0.04
                        ? (isRecent ? TewTheme.accent : TewTheme.accent.opacity(0.55 + val * 0.35))
                        : Color.white.opacity(0.08)
                    RoundedRectangle(cornerRadius: barW * 0.5, style: .continuous)
                        .fill(fill)
                        .frame(width: barW, height: max(3, CGFloat(val) * geo.size.height))
                        .animation(.easeOut(duration: 0.16), value: val)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct ToggleRow: View {
    let icon: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 10) {
            TewIconChip(systemImage: icon, isActive: isOn, size: 30)
            Text(title)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
            Spacer()
            TewSwitch(isOn: $isOn, accessibilityLabelText: title)
        }
        .padding(.vertical, 3)
    }
}
