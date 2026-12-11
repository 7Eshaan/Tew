import SwiftUI
import TewCore

/// Dynamic Island-style menu bar preview.
/// Collapsed: a black island fused to the menu bar (pet · one info page).
/// The small `›` at the right cycles the info page (KPM → Agents → Today →
/// back to KPM); clicking the island body springs open the full panel.
/// Monochrome throughout — colour belongs to the pet artwork only.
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
    @State private var confirmResetCounter: Bool = false
    /// Index into `visibleIslandPages`; the `›` arrow advances it (wrapping).
    @State private var islandPageIndex: Int = 0
    /// Inline-settings accent picker visibility + hex field draft.
    @State private var showAccentPicker: Bool = false
    @State private var accentHexDraft: String = ""

    private var stats: KeystrokeSnapshot { coordinator.keystrokeSnapshot }

    var body: some View {
        ZStack(alignment: .top) {
            if isExpanded {
                if coordinator.islandSettingsPresented {
                    islandSettingsPanel
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    expandedPanel
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            } else {
                island
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
            }
        }
        .frame(width: 392, alignment: .top)
        .padding(.horizontal, 10)
        // Collapsed island sits flush against the menu bar (no top gap);
        // the expanded panel keeps a small gap like a floating card.
        .padding(.top, isExpanded ? 10 : 0)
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
        .animation(.spring(response: 0.48, dampingFraction: 0.84), value: coordinator.islandSettingsPresented)
        .onChange(of: isExpanded) { _, newValue in
            if !newValue && coordinator.islandSettingsPresented {
                coordinator.islandSettingsPresented = false
            }
        }
    }

    private func toggleExpanded() {
        withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
            isExpanded.toggle()
        }
    }

    // MARK: - Collapsed island

    /// Info pages cycled by the `›` arrow. The Agents page only exists while
    /// agent tracking is enabled, so the cycle is KPM → Agents → Today when
    /// enabled and KPM → Today otherwise.
    private enum IslandPage: Int, CaseIterable {
        case kpm
        case agents
        case today
    }

    private var visibleIslandPages: [IslandPage] {
        coordinator.preferences.agentTrackingEnabled ? [.kpm, .agents, .today] : [.kpm, .today]
    }

    private var islandPage: IslandPage {
        let pages = visibleIslandPages
        return pages[min(max(islandPageIndex, 0), pages.count - 1)]
    }

    private func nextIslandPage() {
        let pages = visibleIslandPages
        let current = pages.firstIndex(of: islandPage) ?? 0
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            islandPageIndex = (current + 1) % pages.count
        }
    }

    /// Black island fused to the menu bar: straight top edge flush with the
    /// menu bar, concave shoulders flaring out at the top and narrowing to
    /// the body, flat bottom. No stroke/shadow — it should read as part of
    /// the menu bar, not a floating pill.
    private var island: some View {
        HStack(spacing: 5) {
            PetLayerCanvasView(
                coordinator: coordinator,
                style: .fullColor,
                forcedDarkAppearance: true,
                onTap: { coordinator.triggerPetted() }
            )
            .frame(width: 36, height: 28)
            .help("Click to pet \(coordinator.preferences.petName)")

            // Current info page. The whole area is one explicit button (no
            // container tap gesture: a gesture fired alongside the arrow
            // button and double-toggled the expand state).
            Button(action: toggleExpanded) {
                ZStack(alignment: .leading) {
                    islandPageContent(islandPage)
                        .id(islandPage)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Expand")
            .animation(.spring(response: 0.38, dampingFraction: 0.86), value: islandPage)

            // Tiny page arrow: advances the info page and wraps around.
            if visibleIslandPages.count > 1 {
                Button(action: nextIslandPage) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(TewTheme.textSecondary)
                        .frame(width: 14, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Next detail")
                .accessibilityLabel("Show next detail")
            }
        }
        .padding(.horizontal, 18)
        .frame(width: 184, height: 48)
        .background(
            DynamicIslandShape()
                .fill(Color(red: 0.04, green: 0.04, blue: 0.04))
        )
        .clipShape(DynamicIslandShape())
    }

    @ViewBuilder
    private func islandPageContent(_ page: IslandPage) -> some View {
        switch page {
        case .kpm:
            HStack(spacing: 4) {
                islandLabel(
                    title: coordinator.preferences.petName,
                    subtitle: coordinator.uiPetState.displayName,
                    dotActive: !(coordinator.uiPetState == .idle || coordinator.uiPetState == .sleeping)
                )
                Spacer(minLength: 2)
                islandValue(
                    value: stats.liveKPM.map { "\(Int(round($0)))" } ?? "—",
                    label: "KPM",
                    isDim: stats.liveKPM == nil
                )
            }
        case .agents:
            HStack(spacing: 4) {
                islandLabel(
                    title: "Agents",
                    subtitle: coordinator.agentSnapshot.overallState.displayName,
                    dotActive: coordinator.agentSnapshot.overallState != .idle
                )
                Spacer(minLength: 2)
                islandValue(
                    value: agentIslandValue,
                    label: agentIslandUnit,
                    isDim: coordinator.agentSnapshot.activeSessions.isEmpty && coordinator.agentSnapshot.totalAgentSecondsToday < 60
                )
            }
        case .today:
            HStack(spacing: 4) {
                islandLabel(
                    title: "Today",
                    subtitle: stats.currentStreakDays > 0 ? "\(stats.currentStreakDays)d streak" : "New streak",
                    dotActive: stats.currentStreakDays > 0
                )
                Spacer(minLength: 2)
                islandValue(
                    value: stats.keystrokesToday.formatted(),
                    label: "",
                    isDim: stats.keystrokesToday == 0
                )
            }
        }
    }

    /// Big trailing figure for the current agent page: live session count if
    /// any, else today's accumulated agent time.
    private var agentIslandValue: String {
        let snap = coordinator.agentSnapshot
        if !snap.activeSessions.isEmpty {
            return "\(snap.activeSessions.count)"
        }
        if snap.totalAgentSecondsToday >= 60 {
            return formatDuration(snap.totalAgentSecondsToday)
        }
        return "—"
    }

    private var agentIslandUnit: String {
        coordinator.agentSnapshot.activeSessions.isEmpty ? "today" : "live"
    }

    private func islandLabel(title: String, subtitle: String, dotActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(TewTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            HStack(spacing: 4) {
                Circle()
                    .fill(dotActive ? TewTheme.textPrimary : TewTheme.textTertiary)
                    .frame(width: 5, height: 5)
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(TewTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(width: 42, alignment: .leading)
    }

    private func islandValue(value: String, label: String, isDim: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(isDim ? TewTheme.textTertiary : TewTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 7.5, weight: .semibold))
                    .foregroundStyle(TewTheme.textTertiary)
                    .lineLimit(1)
            }
        }
        .frame(width: 40, alignment: .trailing)
    }

    // MARK: - Inline settings page (right-click → Settings)
    //
    // Same island window, same monochrome panel style as the stats panel —
    // just a taller page. Deep setup flows (hook diffs, motion tuning)
    // stay in the full Settings window, one tap away from here.

    private var islandSettingsPanel: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
                        coordinator.islandSettingsPresented = false
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(TewTheme.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(TewTheme.creme.opacity(0.07)))
                        .overlay(Circle().strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Back")

                Text("Settings")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(TewTheme.textPrimary)

                Spacer()
            }

            headerSection
            settingsTogglesTile
            agentsSummaryTile
            spritePickerSection

            if showAccentPicker {
                accentPickerSection
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 8) {
                Button("Full settings…", action: onOpenSettings)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(TewTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(TewTheme.cardFillStrong))
                    .buttonStyle(.plain)

                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                        showAccentPicker.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(TewTheme.accent)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(TewTheme.creme.opacity(0.35), lineWidth: 1))
                        Text("Accent")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(TewTheme.textPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(TewTheme.cardFillStrong))
                }
                .buttonStyle(.plain)
                .help("Choose accent colour")

                Spacer()

                Button("Quit", action: onQuit)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(TewTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .buttonStyle(.plain)
            }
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
        .onAppear { coordinator.refreshInstalledAgentHooks() }
    }

    private var settingsTogglesTile: some View {
        TewTile {
            VStack(spacing: 2) {
                ToggleRow(icon: "keyboard",
                          title: "Keystrokes in menu bar", isOn: $coordinator.preferences.showKeystrokeCountInMenuBar)
                Divider().overlay(TewTheme.creme.opacity(0.06))
                ToggleRow(icon: "cpu",
                          title: "AI agent tracking", isOn: $coordinator.preferences.agentTrackingEnabled)
                Divider().overlay(TewTheme.creme.opacity(0.06))
                ToggleRow(icon: "power",
                          title: "Launch at login",
                          isOn: Binding(
                            get: { loginService.isEnabled },
                            set: { loginService.setEnabled($0) }
                          ))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private var agentsSummaryTile: some View {
        TewTile {
            HStack(spacing: 8) {
                TewIconChip(systemImage: "cpu", isActive: coordinator.preferences.agentTrackingEnabled, size: 32)

                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Agents")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TewTheme.textPrimary)
                    Text(coordinator.preferences.agentTrackingEnabled
                         ? "\(coordinator.installedAgentHooks.count) of \(AgentProvider.allCases.count) hooks installed"
                         : "Tracking off")
                        .font(.caption2)
                        .foregroundStyle(TewTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Button("Set up…", action: onOpenAgentSettings)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(TewTheme.textPrimary)
                    .underline()
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private var spritePickerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PET")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(TewTheme.textTertiary)

            HStack(spacing: 8) {
                ForEach(BuiltInSpriteID.allCases) { sprite in
                    let isSelected = coordinator.preferences.selectedCustomSpriteID == nil
                        && coordinator.preferences.selectedBuiltInSprite == sprite
                    Button {
                        coordinator.preferences.selectedCustomSpriteID = nil
                        coordinator.preferences.selectedBuiltInSprite = sprite
                    } label: {
                        TewGridTile(isSelected: isSelected) {
                            VStack(spacing: 4) {
                                PetLayerCanvasView(
                                    coordinator: coordinator,
                                    style: .fullColor,
                                    forcedDarkAppearance: true,
                                    forcedSelection: .builtIn(sprite)
                                )
                                .frame(height: 44)
                                Text(sprite.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(TewTheme.textPrimary)
                                    .lineLimit(1)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Accent picker (inline settings)

    private static let accentPresets: [(name: String, hex: String)] = [
        ("Crème", "#FFE3A3"),
        ("Amber", "#FFB547"),
        ("Coral", "#FF7A59"),
        ("Rose", "#FF8FA3"),
        ("Violet", "#B79CFF"),
        ("Sky", "#7AC5FF"),
        ("Mint", "#7FE0B2"),
        ("Mono", "#F2F2F2"),
    ]

    private func applyAccentHexDraft() {
        if let normalized = TewTheme.normalizedHex(accentHexDraft) {
            coordinator.accentColorHex = normalized
            accentHexDraft = normalized
        } else {
            accentHexDraft = coordinator.accentColorHex ?? TewTheme.defaultAccentHex
        }
    }

    private var accentPickerSection: some View {
        TewTile {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Accent colour")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(TewTheme.textPrimary)

                    Spacer()

                    if coordinator.accentColorHex != nil {
                        Button("Reset") { coordinator.resetAccentColor() }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(TewTheme.textSecondary)
                            .buttonStyle(.plain)
                            .help("Back to the default crème")
                    }

                    TextField("#RRGGBB", text: $accentHexDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 84)
                        .onSubmit { applyAccentHexDraft() }
                        .help("Hex colour, e.g. #FF8FA3 — press Return to apply")
                }

                HStack(spacing: 10) {
                    ForEach(Self.accentPresets, id: \.hex) { preset in
                        let isCurrent = (coordinator.accentColorHex ?? TewTheme.defaultAccentHex) == preset.hex
                        Button {
                            coordinator.accentColorHex = preset.hex
                        } label: {
                            Circle()
                                .fill(Color(nsColor: TewTheme.nsColor(fromHex: preset.hex) ?? .black))
                                .frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(isCurrent ? TewTheme.textPrimary : Color.white.opacity(0.18), lineWidth: isCurrent ? 2 : 1))
                                .overlay {
                                    if isCurrent {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(.black.opacity(0.7))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .help(preset.name)
                    }
                    Spacer()
                }

                ColorPicker(
                    "Custom colour…",
                    selection: Binding(
                        get: { TewTheme.accent },
                        set: { coordinator.setAccentColor($0) }
                    ),
                    supportsOpacity: false
                )
                .font(.caption.weight(.medium))
                .help("Opens the system colour panel: wheel, sliders, palettes & eyedropper")

                Text("Applies everywhere instantly — island, panel, settings, switches and links.")
                    .font(.caption2)
                    .foregroundStyle(TewTheme.textTertiary)
            }
            .padding(12)
        }
        .onAppear {
            accentHexDraft = coordinator.accentColorHex ?? TewTheme.defaultAccentHex
        }
        .onChange(of: coordinator.accentColorHex) { _, newValue in
            accentHexDraft = newValue ?? TewTheme.defaultAccentHex
        }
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
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.accent)
                        } else {
                            Button("Enable counting") { inputMonitor.requestInputMonitoring() }
                                .buttonStyle(.plain)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TewTheme.accent)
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

/// Silhouette of the collapsed island: a tab hanging flush from the menu
/// bar. The top edge sits against the menu bar, the sides drop straight
/// down at full width, and each bottom corner is a single arc into the
/// flat bottom edge. No bulge beyond the top width, no taper, no shelf —
/// the only curves are the two bottom corners (plus a small softening
/// radius where the top meets the menu bar).
private struct DynamicIslandShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let topRadius: CGFloat = 6
        let bottomRadius: CGFloat = 22

        var path = Path()
        path.move(to: CGPoint(x: topRadius, y: 0))
        path.addLine(to: CGPoint(x: w - topRadius, y: 0))
        path.addQuadCurve(
            to: CGPoint(x: w, y: topRadius),
            control: CGPoint(x: w, y: 0)
        )
        path.addLine(to: CGPoint(x: w, y: h - bottomRadius))
        path.addQuadCurve(
            to: CGPoint(x: w - bottomRadius, y: h),
            control: CGPoint(x: w, y: h)
        )
        path.addLine(to: CGPoint(x: bottomRadius, y: h))
        path.addQuadCurve(
            to: CGPoint(x: 0, y: h - bottomRadius),
            control: CGPoint(x: 0, y: h)
        )
        path.addLine(to: CGPoint(x: 0, y: topRadius))
        path.addQuadCurve(
            to: CGPoint(x: topRadius, y: 0),
            control: CGPoint(x: 0, y: 0)
        )
        path.closeSubpath()
        return path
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
            TewSwitch(isOn: $isOn, accessibilityLabelText: title)
        }
        .padding(.vertical, 3)
    }
}
