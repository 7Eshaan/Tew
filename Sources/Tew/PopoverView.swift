import SwiftUI
import TewCore

/// Unified Dynamic Island preview & settings panel.
/// - Collapsed: concave-shoulder obsidian island fused flush to the menu bar.
///   Side arrow (`›`) switches between live typing/agent context and 5h AI usage rings
///   (official provider logos & brand colors; hover any ring for 5h + weekly breakdown).
/// - Expanded: merges the live overview and all settings (`Home` | `Pet` | `Agents` | `⚙︎`)
///   into one seamless obsidian panel — no separate Settings window required.
struct PopoverView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var loginService: LaunchAtLoginService
    @ObservedObject var usageMonitor: AgentUsageMonitor
    @ObservedObject var spriteManager: SpritePackManager
    @ObservedObject var updateChecker: UpdateChecker
    @Binding var isExpanded: Bool
    var onContentHeightChanged: ((CGFloat) -> Void)? = nil
    var onShowOnboarding: () -> Void = {}
    var onCheckMenuBarVisibility: () -> Void = {}
    var onQuit: () -> Void

    @FocusState private var nameFieldFocused: Bool
    @State private var showUsagePage: Bool = false
    @State private var hoveredUsageProvider: AgentProvider? = nil
    @State private var hoveredExpandedProvider: AgentProvider? = nil
    @State private var collapsedHoverClearTask: Task<Void, Never>? = nil
    @State private var expandedHoverClearTask: Task<Void, Never>? = nil

    private var stats: KeystrokeSnapshot { coordinator.keystrokeSnapshot }

    private var isActivelyTyping: Bool {
        coordinator.uiLiveKPM > 0 || [.tappingSlow, .tappingFast, .frenzy, .winded].contains(coordinator.uiPetState)
    }

    private var hasActiveAgent: Bool {
        coordinator.preferences.agentTrackingEnabled && coordinator.agentSnapshot.overallState != .idle
    }

    private var canShowUsageSwitch: Bool {
        coordinator.preferences.showUsageLimits || !usageMonitor.snapshots.isEmpty || coordinator.preferences.agentTrackingEnabled
    }

    private var hoveredSnapshot: AgentUsageSnapshot? {
        guard let provider = hoveredUsageProvider else { return nil }
        return usageMonitor.snapshots.first(where: { $0.provider == provider })
    }

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded {
                expandedPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else {
                VStack(spacing: 6) {
                    collapsedIsland
                    if showUsagePage && !usageMonitor.snapshots.isEmpty {
                        // Fixed-height transparent slot prevents NSWindow frame resizes
                        // during hover, eliminating AppKit NSTrackingArea flicker loops.
                        ZStack(alignment: .top) {
                            if let snap = hoveredSnapshot {
                                UsageHoverTooltipCard(snapshot: snap)
                                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                            }
                        }
                        .frame(width: 254, height: 116, alignment: .top)
                        .allowsHitTesting(false)
                        .animation(.easeOut(duration: 0.15), value: hoveredUsageProvider)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: 392, alignment: .top)
        .padding(.horizontal, 10)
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
        .animation(.spring(response: 0.42, dampingFraction: 0.84), value: isExpanded)
        .onChange(of: isExpanded) { _, expanded in
            if expanded {
                collapsedHoverClearTask?.cancel()
                hoveredUsageProvider = nil
            }
        }
        .onChange(of: showUsagePage) { _, showing in
            if !showing {
                collapsedHoverClearTask?.cancel()
                hoveredUsageProvider = nil
            }
        }
        .onChange(of: coordinator.isPopoverOpen) { _, open in
            if !open {
                collapsedHoverClearTask?.cancel()
                expandedHoverClearTask?.cancel()
                hoveredUsageProvider = nil
                hoveredExpandedProvider = nil
                showUsagePage = false
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
            isExpanded.toggle()
        }
    }

    private func openTab(_ tab: IslandTab) {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            coordinator.islandTab = tab
            if !isExpanded { isExpanded = true }
        }
    }

    private func toggleUsagePage() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            showUsagePage.toggle()
        }
    }

    // MARK: - Collapsed Dynamic Island (Live Context <-> 5h Brand Usage Rings)

    private var collapsedIsland: some View {
        HStack(spacing: 7) {
            PetLayerCanvasView(
                coordinator: coordinator,
                style: .fullColor,
                forcedDarkAppearance: true,
                onTap: { coordinator.triggerPetted() }
            )
            .frame(width: 40, height: 28)
            .help("Click to pet \(coordinator.preferences.petName)")

            ZStack(alignment: .leading) {
                if showUsagePage && canShowUsageSwitch {
                    collapsedUsageRingsView
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .trailing).combined(with: .opacity)
                        ))
                } else {
                    Button(action: toggleExpanded) {
                        HStack(spacing: 7) {
                            if hasActiveAgent {
                                collapsedAgentReadout
                            } else if isActivelyTyping {
                                collapsedTypingReadout
                            } else {
                                collapsedIdleReadout
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 36)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Expand panel")
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 36)
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: showUsagePage)

            if canShowUsageSwitch {
                Button(action: toggleUsagePage) {
                    Image(systemName: showUsagePage ? "chevron.left" : "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(showUsagePage ? TewTheme.accent : TewTheme.textSecondary)
                        .frame(width: 16, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(showUsagePage ? "Back to live rhythm" : "Show 5-hour AI usage limits")
                .accessibilityLabel(showUsagePage ? "Show live rhythm" : "Show AI usage limits")
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, canShowUsageSwitch ? 20 : 24)
        .frame(width: canShowUsageSwitch ? 268 : 242, height: 48)
        .background(
            DynamicIslandShape()
                .fill(Color(red: 0.03, green: 0.03, blue: 0.035))
        )
        .clipShape(DynamicIslandShape())
    }

    @ViewBuilder
    private var collapsedUsageRingsView: some View {
        let now = Date().timeIntervalSince1970
        let snaps = usageMonitor.snapshots

        if snaps.isEmpty {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("5h Limits")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                    Text("No data yet")
                        .font(.system(size: 9))
                        .foregroundStyle(TewTheme.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                Button("Set up") {
                    openTab(.agents)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.accent)
            }
        } else {
            HStack(spacing: 8) {
                ForEach(snaps.prefix(4)) { snap in
                    let pct = snap.primaryPercent(at: now)
                    let isHovered = hoveredUsageProvider == snap.provider
                    Button(action: toggleExpanded) {
                        UsageRingGauge(
                            provider: snap.provider,
                            percent: pct,
                            size: 27,
                            lineWidth: 2.7,
                            isHighlighted: isHovered
                        )
                        .padding(2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        setCollapsedHover(provider: snap.provider, hovering: hovering)
                    }
                }
                Spacer(minLength: 0)
            }
        }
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

    // MARK: - Unified Expanded Panel (Home + Pet + Agents + System)

    private var expandedPanel: some View {
        VStack(spacing: 11) {
            headerSection
            expandedTabBar

            switch coordinator.islandTab {
            case .home:
                homeTabContent
            case .pet:
                ScrollView {
                    IslandPetTab(coordinator: coordinator, spriteManager: spriteManager)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 430)
            case .agents:
                ScrollView {
                    IslandAgentsTab(coordinator: coordinator, usageMonitor: usageMonitor)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 430)
            case .system:
                ScrollView {
                    IslandSystemTab(
                        coordinator: coordinator,
                        inputMonitor: inputMonitor,
                        loginService: loginService,
                        updateChecker: updateChecker,
                        onShowOnboarding: onShowOnboarding,
                        onCheckMenuBarVisibility: onCheckMenuBarVisibility
                    )
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: 430)
            }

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
        .animation(.easeInOut(duration: 0.16), value: coordinator.islandTab)
    }

    private var expandedTabBar: some View {
        HStack(spacing: 3) {
            ForEach(IslandTab.allCases) { tab in
                let isSelected = coordinator.islandTab == tab
                Button {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                        coordinator.islandTab = tab
                    }
                } label: {
                    Group {
                        if tab == .system {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 11, weight: .semibold))
                        } else {
                            Text(tab.rawValue)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        }
                    }
                    .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                    .frame(maxWidth: tab == .system ? 38 : .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(isSelected ? TewTheme.cardFillStrong : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(isSelected ? TewTheme.accent.opacity(0.50) : Color.clear, lineWidth: 1)
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(tab.rawValue)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
        )
    }

    // MARK: - Home Tab Content

    private var homeTabContent: some View {
        VStack(spacing: 11) {
            keystrokeHeroCard
            summaryMetricsRow

            if coordinator.preferences.showUsageLimits || coordinator.preferences.agentTrackingEnabled || !usageMonitor.snapshots.isEmpty {
                usageAndAgentsCard
            }
        }
    }

    // MARK: Header (Pet + Editable Name + Collapse)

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
            .frame(width: 82, height: 64)
            .help("Click to pet \(coordinator.preferences.petName)")

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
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
                    let awaitingRelaunch = inputMonitor.mode == .needsRelaunch || inputMonitor.mode == .promptSuppressedFallback
                    HStack(spacing: 6) {
                        Text(awaitingRelaunch ? "Relaunch to activate" : "Counter paused")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(TewTheme.textTertiary)
                        if awaitingRelaunch {
                            Button("Relaunch") { inputMonitor.relaunchApp() }
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.accent)
                            Button("Settings") { inputMonitor.openInputMonitoringSettings() }
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(TewTheme.textSecondary)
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
        case .idle, .sleeping: return TewTheme.textTertiary
        case .agentNeedsYou: return TewTheme.amberAlert
        case .agentWorking: return TewTheme.mintLive
        default: return TewTheme.accent
        }
    }

    // MARK: - Keystroke & Rhythm Hero

    private var keystrokeHeroCard: some View {
        TewTile(radius: TewTheme.heroRadius) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        TewSectionLabel("Keystrokes")
                        Text(stats.totalKeystrokes.formatted())
                            .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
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

                TypingRhythmGraph(bars: coordinator.rhythmBars)
                    .frame(height: 22)

                Text(keystrokeStatusLine)
                    .font(.caption2)
                    .foregroundStyle(TewTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(14)
        }
    }

    private var keystrokeStatusLine: String {
        if !inputMonitor.isCountingActive {
            if inputMonitor.mode == .needsRelaunch || inputMonitor.mode == .promptSuppressedFallback {
                return "Toggle Tew on in Input Monitoring, then relaunch Tew."
            }
            return stats.hasAnyActivity
                ? "Counter paused — enable access to resume counting."
                : "Enable keystroke counter for exact totals & KPM."
        }
        if stats.keystrokesToday == 0 {
            return "Keystroke counter active — start typing to count."
        }
        return "Today: \(stats.keystrokesToday.formatted()) · Session: \(stats.sessionKeystrokes.formatted())"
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

    // MARK: - Usage Limits & Optional Active Agent Sessions Card

    private var usageAndAgentsCard: some View {
        let agentSnap = coordinator.agentSnapshot
        let now = Date().timeIntervalSince1970
        let hooksActive = coordinator.preferences.agentTrackingEnabled
        let isNeedsYou = hooksActive && agentSnap.overallState == .needsYou

        return TewTile(stroke: isNeedsYou ? TewTheme.amberAlert.opacity(0.55) : TewTheme.cardStroke) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    if hooksActive && agentSnap.overallState != .idle {
                        Circle()
                            .fill(isNeedsYou ? TewTheme.amberAlert : TewTheme.mintLive)
                            .frame(width: 7, height: 7)
                        Text("AI Agents · \(agentSnap.overallState.displayName)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isNeedsYou ? TewTheme.amberAlert : TewTheme.textPrimary)
                    } else {
                        TewSectionLabel("AI Usage Limits")
                    }

                    Spacer()

                    if hooksActive && agentSnap.totalAgentSecondsToday >= 1.0 {
                        Text("\(formatDuration(agentSnap.totalAgentSecondsToday)) today")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TewTheme.textSecondary)
                    }

                    Button("Configure") {
                        openTab(.agents)
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TewTheme.accent)
                }

                // Active hook sessions (only when optional hooks are enabled & running)
                if hooksActive && !agentSnap.activeSessions.isEmpty {
                    ForEach(agentSnap.activeSessions.prefix(2)) { session in
                        HStack(spacing: 6) {
                            ProviderBrandIcon(provider: session.provider, size: 12)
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

                // Usage Limit Rings (Default-on, brand-colored!)
                if !usageMonitor.snapshots.isEmpty {
                    if hooksActive && !agentSnap.activeSessions.isEmpty {
                        Divider().overlay(Color.white.opacity(0.06))
                    }
                    expandedUsageStrip(now: now)
                } else {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            ProviderBrandIcon(provider: .claudeCode, size: 13)
                            ProviderBrandIcon(provider: .codex, size: 13)
                            ProviderBrandIcon(provider: .antigravity, size: 13)
                        }
                        Text("Codex reads locally · enable Claude or Antigravity statusLine")
                            .font(.system(size: 10))
                            .foregroundStyle(TewTheme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private func setCollapsedHover(provider: AgentProvider, hovering: Bool) {
        collapsedHoverClearTask?.cancel()
        if hovering {
            hoveredUsageProvider = provider
        } else if hoveredUsageProvider == provider {
            collapsedHoverClearTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                if !Task.isCancelled && hoveredUsageProvider == provider {
                    hoveredUsageProvider = nil
                }
            }
        }
    }

    private func setExpandedHover(provider: AgentProvider, hovering: Bool) {
        expandedHoverClearTask?.cancel()
        if hovering {
            hoveredExpandedProvider = provider
        } else if hoveredExpandedProvider == provider {
            expandedHoverClearTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                if !Task.isCancelled && hoveredExpandedProvider == provider {
                    hoveredExpandedProvider = nil
                }
            }
        }
    }

    @ViewBuilder
    private func expandedUsageStrip(now: TimeInterval) -> some View {
        let visibleSnaps = Array(usageMonitor.snapshots.prefix(3))
        let isCompactThree = visibleSnaps.count >= 3

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                ForEach(visibleSnaps) { snap in
                    let brand = TewTheme.providerColor(for: snap.provider)
                    let isHovered = hoveredExpandedProvider == snap.provider
                    let fiveText = snap.fiveHour.map { "5h \(Int(round($0.effectiveUsedPercent(at: now))))%" }
                    let weekText = snap.weekly.map { "Wk \(Int(round($0.effectiveUsedPercent(at: now))))%" }
                    let joinedMetrics = [fiveText, weekText].compactMap { $0 }.joined(separator: " · ")

                    HStack(spacing: isCompactThree ? 6 : 7) {
                        UsageRingGauge(
                            provider: snap.provider,
                            percent: snap.primaryPercent(at: now),
                            size: isCompactThree ? 25 : 27,
                            lineWidth: 2.6,
                            isHighlighted: isHovered
                        )

                        VStack(alignment: .leading, spacing: 1) {
                            Text(shortProviderName(snap.provider))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                                .lineLimit(1)
                            if isCompactThree {
                                if let f = fiveText {
                                    Text(f)
                                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                                        .foregroundStyle(TewTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                if let w = weekText {
                                    Text(w)
                                        .font(.system(size: 9).monospacedDigit())
                                        .foregroundStyle(TewTheme.textTertiary)
                                        .lineLimit(1)
                                }
                            } else {
                                Text(joinedMetrics)
                                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(TewTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, isCompactThree ? 6 : 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isHovered ? brand.opacity(0.14) : brand.opacity(0.055))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(isHovered ? brand.opacity(0.45) : brand.opacity(0.14), lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .onHover { hovering in
                        setExpandedHover(provider: snap.provider, hovering: hovering)
                    }
                }
            }

            // Fixed-height detail footer: zero layout shift on hover!
            HStack(spacing: 6) {
                if let hovered = hoveredExpandedProvider,
                   let snap = usageMonitor.snapshots.first(where: { $0.provider == hovered }) {
                    let fiveReset = snap.fiveHour?.formattedResetCountdown(at: now)
                    let weekReset = snap.weekly?.formattedResetCountdown(at: now)
                    let resetParts: [String] = [
                        fiveReset.map { "5h resets \($0)" },
                        weekReset.map { "Weekly \($0)" }
                    ].compactMap { $0 }

                    ProviderBrandIcon(provider: snap.provider, size: 11)
                    Text(snap.provider.displayName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(TewTheme.providerColor(for: snap.provider))
                    if !resetParts.isEmpty {
                        Text(resetParts.joined(separator: " · "))
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(TewTheme.textSecondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("Hover a ring for 5h & weekly reset countdowns")
                        .font(.system(size: 10))
                        .foregroundStyle(TewTheme.textTertiary)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 15, alignment: .leading)
        }
        .animation(.easeOut(duration: 0.14), value: hoveredExpandedProvider)
    }

    private func shortProviderName(_ provider: AgentProvider) -> String {
        switch provider {
        case .claudeCode: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "AGY"
        case .opencode: "OpenCode"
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

    // MARK: - Footer

    private var footerSection: some View {
        HStack(spacing: 8) {
            Text("100% local · stays on your Mac")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(TewTheme.textTertiary)
            Spacer()
            Button("Quit Tew", action: onQuit)
                .buttonStyle(TewSecondaryButtonStyle(compact: true))
        }
    }
}

// MARK: - Circular Brand Usage Ring Gauge & Hover Tooltip

/// Circular radial progress gauge following each provider's official brand palette
/// and carrying its official vector logo on the bottom rim.
struct UsageRingGauge: View {
    let provider: AgentProvider
    let percent: Double
    var size: CGFloat = 27
    var lineWidth: CGFloat = 2.7
    var isHighlighted: Bool = false

    private var clampedFraction: CGFloat {
        CGFloat(min(100.0, max(0.0, percent)) / 100.0)
    }

    private var isCritical: Bool { percent >= 90 }

    var body: some View {
        let brand = TewTheme.providerColor(for: provider)

        ZStack {
            Circle()
                .stroke(brand.opacity(isHighlighted ? 0.28 : 0.16), lineWidth: lineWidth)

            if isCritical {
                Circle()
                    .trim(from: 0, to: max(0.03, clampedFraction))
                    .stroke(Color(red: 1.00, green: 0.36, blue: 0.42), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            } else {
                Circle()
                    .trim(from: 0, to: max(0.03, clampedFraction))
                    .stroke(TewTheme.providerGradient(for: provider), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            Text("\(Int(round(percent)))")
                .font(.system(size: size * 0.31, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isCritical ? Color(red: 1.00, green: 0.45, blue: 0.50) : TewTheme.textPrimary)

            // Crisp tiny official brand logo anchored on the bottom rim
            ZStack {
                Circle()
                    .fill(Color(red: 0.03, green: 0.03, blue: 0.038))
                    .frame(width: 11, height: 11)
                ProviderBrandIcon(provider: provider, size: 7.5)
            }
            .offset(y: size * 0.48)
        }
        .frame(width: size, height: size)
        .scaleEffect(isHighlighted ? 1.07 : 1.0)
        .animation(.easeOut(duration: 0.15), value: isHighlighted)
        .animation(.easeOut(duration: 0.25), value: percent)
    }
}

/// Brand-themed obsidian hover tooltip gliding cleanly beneath the collapsed Dynamic Island.
private struct UsageHoverTooltipCard: View {
    let snapshot: AgentUsageSnapshot

    var body: some View {
        let now = Date().timeIntervalSince1970
        let brand = TewTheme.providerColor(for: snapshot.provider)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                ProviderBrandBadge(provider: snapshot.provider, size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(snapshot.provider.displayName)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                    Text(snapshot.source.displayName)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(brand.opacity(0.85))
                }
                Spacer()
            }

            if let five = snapshot.fiveHour {
                usageBarRow(
                    label: "5-Hour",
                    percent: five.effectiveUsedPercent(at: now),
                    resetText: five.formattedResetCountdown(at: now),
                    provider: snapshot.provider
                )
            }

            if let week = snapshot.weekly {
                usageBarRow(
                    label: "Weekly",
                    percent: week.effectiveUsedPercent(at: now),
                    resetText: week.formattedResetCountdown(at: now),
                    provider: snapshot.provider
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 248)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.04, green: 0.04, blue: 0.048))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(brand.opacity(0.32), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.48), radius: 14, y: 6)
    }

    private func usageBarRow(label: String, percent: Double, resetText: String?, provider: AgentProvider) -> some View {
        let isCritical = percent >= 90
        let pctColor: Color = isCritical
            ? Color(red: 1.00, green: 0.42, blue: 0.48)
            : (percent >= 75 ? TewTheme.amberAlert : TewTheme.textPrimary)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(TewTheme.textSecondary)
                Spacer()
                if let resetText {
                    Text("resets \(resetText)")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(TewTheme.textTertiary)
                }
                Text("\(Int(round(percent)))%")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(pctColor)
                    .frame(minWidth: 32, alignment: .trailing)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(TewTheme.providerColor(for: provider).opacity(0.14))
                    if isCritical {
                        Capsule()
                            .fill(Color(red: 1.00, green: 0.36, blue: 0.42))
                            .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, percent)) / 100.0)))
                    } else {
                        Capsule()
                            .fill(TewTheme.providerGradient(for: provider))
                            .frame(width: max(4, geo.size.width * CGFloat(min(100, max(0, percent)) / 100.0)))
                    }
                }
            }
            .frame(height: 5)
        }
    }
}

/// True concave-shoulder Dynamic Island silhouette fused flush to the macOS menu bar.
private struct DynamicIslandShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let shoulder: CGFloat = 12
        let bottomRadius: CGFloat = 20

        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addQuadCurve(
            to: CGPoint(x: shoulder, y: shoulder),
            control: CGPoint(x: shoulder, y: 0)
        )
        path.addLine(to: CGPoint(x: shoulder, y: h - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: shoulder + bottomRadius, y: h),
            control: CGPoint(x: shoulder, y: h)
        )
        path.addLine(to: CGPoint(x: w - shoulder - bottomRadius, y: h))
        path.addQuadCurve(
            to: CGPoint(x: w - shoulder, y: h - bottomRadius),
            control: CGPoint(x: w - shoulder, y: h)
        )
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
