import AppKit
import SwiftUI
import TewCore
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case customization = "Pet & Look"
    case agents = "AI Agents"
    case general = "General"

    var id: String { rawValue }
}

struct SettingsWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var spriteManager: SpritePackManager
    @ObservedObject var loginService: LaunchAtLoginService
    @ObservedObject var updateChecker: UpdateChecker
    var onShowOnboarding: () -> Void
    var onCheckMenuBarVisibility: () -> Void = {}

    init(
        coordinator: PetCoordinator,
        inputMonitor: InputMonitorService,
        spriteManager: SpritePackManager,
        loginService: LaunchAtLoginService,
        updateChecker: UpdateChecker,
        onShowOnboarding: @escaping () -> Void,
        onCheckMenuBarVisibility: @escaping () -> Void = {},
        initialTab: SettingsTab = .customization
    ) {
        self.coordinator = coordinator
        self.inputMonitor = inputMonitor
        self.spriteManager = spriteManager
        self.loginService = loginService
        self.updateChecker = updateChecker
        self.onShowOnboarding = onShowOnboarding
        self.onCheckMenuBarVisibility = onCheckMenuBarVisibility
        _selectedTab = State(initialValue: initialTab)
    }

    @State private var selectedTab: SettingsTab = .customization
    @State private var isDropTargeted: Bool = false
    @State private var pendingHookChange: HookConfigFileChange?
    @State private var pendingIsRemoval: Bool = false
    @State private var hookStatusMessage: String?
    @State private var hookErrorMessage: String?
    @State private var confirmResetCounter: Bool = false
    @State private var visibilityCheckFeedback: String?

    var body: some View {
        ZStack {
            TewBackground()
            VStack(spacing: 0) {
                tabBar
                    .padding(.horizontal, 18)
                    .padding(.top, 34)
                    .padding(.bottom, 10)

                ScrollView {
                    switch selectedTab {
                    case .customization:
                        customizationTab
                    case .agents:
                        agentsTab
                    case .general:
                        generalTab
                    }
                }
                .scrollIndicators(.hidden)
            }
            .frame(width: 680)
        }
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
        .onAppear {
            coordinator.refreshInstalledAgentHooks()
        }
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(isSelected ? TewTheme.cardFillStrong : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(isSelected ? TewTheme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.white.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
        )
    }

    // MARK: - Tab 1: Pet & Look

    private var customizationTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Live interactive hero
            HStack(spacing: 16) {
                TewTile(radius: 20, fill: Color.white.opacity(0.05), stroke: Color.white.opacity(0.13)) {
                    PetLayerCanvasView(
                        coordinator: coordinator,
                        style: .fullColor,
                        forcedDarkAppearance: true,
                        onTap: { coordinator.triggerPetted() }
                    )
                    .padding(8)
                }
                .frame(width: 210, height: 128)

                VStack(alignment: .leading, spacing: 10) {
                    TewSectionLabel("Companion Name")
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(TewTextFieldStyle())
                        .frame(width: 220)

                    HStack(spacing: 8) {
                        Button("Tap Left") { coordinator.triggerTap(isLeft: true) }
                        Button("Tap Right") { coordinator.triggerTap(isLeft: false) }
                        Button("Pet ♥") { coordinator.triggerPetted() }
                        Button("Sleep") { coordinator.sleepNow() }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))

                    Text("Click the preview to pet, or test bongo paws & animations live.")
                        .font(.system(size: 11))
                        .foregroundStyle(TewTheme.textTertiary)
                }
                Spacer()
            }

            // Built-in Companions
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Built-in Companions")
                HStack(spacing: 10) {
                    ForEach(BuiltInSpriteID.allCases) { sprite in
                        let isSelected = coordinator.preferences.selectedCustomSpriteID == nil
                            && coordinator.preferences.selectedBuiltInSprite == sprite
                        Button {
                            coordinator.preferences.selectedCustomSpriteID = nil
                            coordinator.preferences.selectedBuiltInSprite = sprite
                        } label: {
                            TewGridTile(isSelected: isSelected) {
                                VStack(alignment: .leading, spacing: 4) {
                                    PetLayerCanvasView(
                                        coordinator: coordinator,
                                        style: .fullColor,
                                        forcedDarkAppearance: true,
                                        forcedSelection: .builtIn(sprite)
                                    )
                                    .frame(height: 64)
                                    Text(sprite.displayName)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    Text(sprite.tagline)
                                        .font(.system(size: 11))
                                        .foregroundStyle(TewTheme.textTertiary)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Curated Theme & Menu Bar Style
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Theme & Menu Bar")
                TewTile {
                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            ForEach(TewThemePreset.allCases) { preset in
                                let isSelected = coordinator.preferences.themePreset == preset
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        coordinator.preferences.themePreset = preset
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(TewTheme.swatchColor(for: preset))
                                            .frame(width: 12, height: 12)
                                            .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                                        Text(preset.displayName)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium, design: .rounded))
                                            .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(isSelected ? TewTheme.cardFillStrong : Color.white.opacity(0.03))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(isSelected ? TewTheme.accent.opacity(0.7) : Color.white.opacity(0.08), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Adaptive monochrome menu bar")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Matches macOS native black/white menu bar icons while keeping agent alerts amber.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            TewSwitch(isOn: $coordinator.preferences.monochromeMenuBar, accessibilityLabelText: "Adaptive monochrome menu bar")
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Pin keystroke count in menu bar")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Shows your all-time keystroke total cleanly beside the pet.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            TewSwitch(isOn: $coordinator.preferences.showKeystrokeCountInMenuBar, accessibilityLabelText: "Pin keystroke count in menu bar")
                        }
                    }
                    .padding(12)
                }
            }

            // Custom Sprite Packs
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Custom Sprite Packs")
                TewTile {
                    VStack(alignment: .leading, spacing: 10) {
                        if !spriteManager.installedPacks.isEmpty {
                            ForEach(spriteManager.installedPacks, id: \.manifest.id) { pack in
                                let isSelected = coordinator.preferences.selectedCustomSpriteID == pack.manifest.id
                                HStack {
                                    Button {
                                        coordinator.preferences.selectedCustomSpriteID = pack.manifest.id
                                    } label: {
                                        HStack(spacing: 7) {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isSelected ? TewTheme.accent : TewTheme.textTertiary)
                                            Text(pack.manifest.name)
                                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                                .foregroundStyle(TewTheme.textPrimary)
                                            Text("(\(pack.manifest.kind.rawValue))")
                                                .font(.system(size: 11))
                                                .foregroundStyle(TewTheme.textTertiary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Spacer()
                                    Button(role: .destructive) {
                                        if coordinator.preferences.selectedCustomSpriteID == pack.manifest.id {
                                            coordinator.preferences.selectedCustomSpriteID = nil
                                        }
                                        spriteManager.removePack(id: pack.manifest.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(TewTheme.textTertiary)
                                }
                            }
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                                .foregroundStyle(isDropTargeted ? TewTheme.accent : Color.white.opacity(0.22))
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(isDropTargeted ? Color.white.opacity(0.07) : Color.clear)
                                )

                            HStack(spacing: 12) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.title3)
                                    .foregroundStyle(TewTheme.textSecondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Drop a sprite pack folder here")
                                        .font(.system(size: 13, weight: .medium, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    Text("manifest.json + PNG/JPG/TIFF frames or vector palette; no executable code.")
                                        .font(.system(size: 11))
                                        .foregroundStyle(TewTheme.textTertiary)
                                }
                                Spacer()
                                Button("Choose Folder…") {
                                    chooseSpritePackFolder()
                                }
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                            .padding(12)
                        }
                        .frame(height: 60)
                        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                            handleSpritePackDrop(providers)
                        }

                        if let msg = spriteManager.lastImportMessage {
                            Text(msg).font(.system(size: 11.5)).foregroundStyle(TewTheme.mintLive)
                        }
                        if let err = spriteManager.lastImportError {
                            Text(err).font(.system(size: 11.5)).foregroundStyle(.red.opacity(0.85))
                        }
                    }
                    .padding(12)
                }
            }
        }
        .padding(18)
    }

    // MARK: - Tab 2: AI Agents

    private var agentsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            TewTile {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        TewIconChip(systemImage: "cpu", isActive: coordinator.preferences.agentTrackingEnabled, activeColor: TewTheme.accent, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Enable AI Agent Tracking")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("Official lifecycle hooks · Never reads prompts or code")
                                .font(.system(size: 11))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Spacer()
                        TewSwitch(isOn: $coordinator.preferences.agentTrackingEnabled, accessibilityLabelText: "Enable AI Agent Tracking")
                    }

                    Divider().overlay(Color.white.opacity(0.06))

                    HStack(spacing: 10) {
                        TewIconChip(systemImage: "bell.badge", isActive: coordinator.preferences.agentAlertSoundEnabled, activeColor: TewTheme.amberAlert, size: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Gentle chime when agents need you or finish")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("Optional soft sound on Needs You and Done transitions (typing stays silent).")
                                .font(.system(size: 11))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Spacer()
                        TewSwitch(isOn: $coordinator.preferences.agentAlertSoundEnabled, accessibilityLabelText: "Gentle agent chime")
                    }
                }
                .padding(12)
            }

            TewSectionLabel("Supported Tools — automatic backup + exact diff before writing")

            TewTile {
                VStack(spacing: 0) {
                    ForEach(AgentProvider.allCases) { provider in
                        let installed = coordinator.installedAgentHooks.contains(provider)
                        let detected = coordinator.detectedAgentProviders.contains(provider)
                        let configURL = HookConfigMerger.defaultConfigURL(for: provider)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(TewTheme.providerColor(for: provider))
                                        .frame(width: 7, height: 7)
                                    Text(provider.displayName)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)

                                    if installed {
                                        statusPill("Connected", foreground: TewTheme.accent, background: TewTheme.accent.opacity(0.16))
                                    } else if detected {
                                        statusPill("Detected on Mac", foreground: TewTheme.mintLive, background: TewTheme.mintLive.opacity(0.14))
                                    } else {
                                        statusPill("Not Connected", foreground: TewTheme.textTertiary, background: Color.white.opacity(0.06))
                                    }
                                }
                                Text(configURL.path)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(TewTheme.textTertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            TewSwitch(isOn: Binding(
                                get: { installed },
                                set: { wantInstall in
                                    prepareHookChange(for: provider, remove: !wantInstall)
                                }
                            ), accessibilityLabelText: "\(provider.displayName) hooks")
                        }
                        .padding(.vertical, 8)

                        if provider != AgentProvider.allCases.last {
                            Divider().overlay(Color.white.opacity(0.06))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }

            if let change = pendingHookChange {
                TewSectionLabel(pendingIsRemoval ? "Confirm Hook Removal — \(change.provider.displayName)" : "Confirm Exact File Changes — \(change.provider.displayName)")

                TewTile(stroke: TewTheme.accent.opacity(0.38)) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(change.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(TewTheme.textSecondary)
                        if change.existedBefore && !pendingIsRemoval {
                            Text("Backup will be saved to: \(TewStorage.hookBackupsDirectory().path)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(TewTheme.textTertiary)
                        }

                        HStack(spacing: 8) {
                            diffPane(title: "Before", text: change.originalContent)
                            diffPane(title: "After", text: change.proposedContent)
                        }

                        HStack(spacing: 8) {
                            Button(pendingIsRemoval ? "Remove Hooks" : "Backup & Install") {
                                applyPendingHookChange(change)
                            }
                            .buttonStyle(TewPrimaryButtonStyle(compact: true))

                            Button("Cancel") {
                                pendingHookChange = nil
                                pendingIsRemoval = false
                            }
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }
                    }
                    .padding(12)
                }
            } else {
                TewSectionLabel("Preview Agent Animations")

                TewTile {
                    HStack(spacing: 8) {
                        Button("Working (Laptop)") { coordinator.simulateAgentState(.working) }
                        Button("Needs You (Wave + !)") { coordinator.simulateAgentState(.needsYou) }
                        Button("Done (Celebrate)") { coordinator.simulateAgentState(.done) }
                        Button("Idle") { coordinator.simulateAgentState(.idle) }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let msg = hookStatusMessage {
                Text(msg).font(.system(size: 11.5)).foregroundStyle(TewTheme.mintLive)
            }
            if let err = hookErrorMessage {
                Text(err).font(.system(size: 11.5)).foregroundStyle(.red.opacity(0.85))
            }
        }
        .padding(18)
    }

    // MARK: - Tab 3: General

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Input Monitoring & Keystroke Counter
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Input Monitoring & Keystrokes")
                TewTile {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            TewIconChip(
                                systemImage: inputMonitor.isCountingActive ? "checkmark.shield.fill" : "keyboard",
                                isActive: inputMonitor.isCountingActive,
                                activeColor: TewTheme.mintLive,
                                size: 32
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(inputMonitor.mode.rawValue)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Tew never inspects or logs typed text — only keyDown timing & hand side.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            if !inputMonitor.isCountingActive {
                                if inputMonitor.mode == .needsRelaunch {
                                    Button("Relaunch") { inputMonitor.relaunchApp() }
                                        .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                } else {
                                    Button("Enable") { inputMonitor.requestInputMonitoring() }
                                        .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                }
                            } else {
                                statusPill("Active", foreground: TewTheme.mintLive, background: TewTheme.mintLive.opacity(0.14))
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Reset keystroke counter")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Erases all-time total, daily counts, streak, and best burst.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            if confirmResetCounter {
                                HStack(spacing: 6) {
                                    Button("Cancel") { confirmResetCounter = false }
                                        .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                    Button("Confirm Reset") {
                                        coordinator.resetKeystrokeCounter()
                                        confirmResetCounter = false
                                    }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                }
                            } else {
                                Button("Reset Counter") { confirmResetCounter = true }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                        }
                    }
                    .padding(12)
                }
            }

            // Behavior & Shortcut
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Behavior")
                TewTile {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Launch at login")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Start Tew automatically when you sign in to macOS.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            if loginService.requiresApproval {
                                Button("Approve in Settings") { loginService.openLoginItemsSettings() }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                            TewSwitch(isOn: Binding(
                                get: { loginService.isEnabled },
                                set: { loginService.setEnabled($0) }
                            ), accessibilityLabelText: "Launch at login")
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Sleep after inactivity")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Pet curls up on the desk and pauses timers (~0% CPU).")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach([(30.0, "30s"), (60.0, "1m"), (120.0, "2m"), (300.0, "5m")], id: \.0) { seconds, label in
                                    let active = abs(coordinator.preferences.sleepTimeoutSeconds - seconds) < 1
                                    Button(label) {
                                        coordinator.preferences.sleepTimeoutSeconds = seconds
                                    }
                                    .font(.system(size: 11.5, weight: active ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(active ? Color.black : TewTheme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? TewTheme.accent : Color.white.opacity(0.06))
                                    )
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Global shortcut")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Opens Settings anytime, even if the menu bar is crowded.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            Text("⌃ ⌥ T")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(TewTheme.textPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.white.opacity(0.08))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                                )
                        }
                    }
                    .padding(12)
                }
            }

            // Updates & Help
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("About & Updates")
                TewTile {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Tew Updates")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text(updateChecker.statusMessage)
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            if updateChecker.availableDownloadURL != nil {
                                Button("Download Update") { updateChecker.openDownloadPage() }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                            }
                            Button(updateChecker.isChecking ? "Checking…" : "Check for Updates") {
                                updateChecker.checkForUpdates()
                            }
                            .disabled(updateChecker.isChecking)
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Help & Troubleshooting")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text(visibilityCheckFeedback ?? "Re-run the welcome tour or inspect menu bar placement.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            Button("Check Menu Bar") {
                                if let issue = coordinator.menuBar.detectVisibilityIssue() {
                                    visibilityCheckFeedback = issue
                                    onCheckMenuBarVisibility()
                                } else {
                                    visibilityCheckFeedback = "Menu bar icon is visible and unobstructed."
                                }
                            }
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))

                            Button("Welcome Tour") { onShowOnboarding() }
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }
                    }
                    .padding(12)
                }
            }
        }
        .padding(18)
    }

    // MARK: - Helpers

    private func statusPill(_ text: String, foreground: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(background))
            .foregroundStyle(foreground)
    }

    private func diffPane(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            TewSectionLabel(title)
            ScrollView {
                Text(text)
                    .font(.system(size: 10, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 110)
            .padding(7)
            .foregroundStyle(TewTheme.textSecondary)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(red: 0.02, green: 0.02, blue: 0.024))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )
            )
        }
    }

    private func prepareHookChange(for provider: AgentProvider, remove: Bool) {
        hookErrorMessage = nil
        hookStatusMessage = nil
        do {
            if remove {
                pendingHookChange = try HookConfigMerger.previewRemove(for: provider)
                pendingIsRemoval = true
            } else {
                let helperPath = coordinator.resolvedHookExecutablePath()
                pendingHookChange = try HookConfigMerger.previewInstall(for: provider, hookExecutablePath: helperPath)
                pendingIsRemoval = false
            }
        } catch {
            hookErrorMessage = error.localizedDescription
        }
    }

    private func applyPendingHookChange(_ change: HookConfigFileChange) {
        hookErrorMessage = nil
        let wasRemoval = pendingIsRemoval
        do {
            let backup = try HookConfigMerger.applyChange(change, backupDirectory: TewStorage.hookBackupsDirectory())
            pendingHookChange = nil
            pendingIsRemoval = false
            coordinator.refreshInstalledAgentHooks()
            if !wasRemoval && !coordinator.preferences.agentTrackingEnabled {
                coordinator.preferences.agentTrackingEnabled = true
            }
            let verb = wasRemoval ? "Removed Tew hooks from" : "Connected"
            if let backup {
                hookStatusMessage = "\(verb) \(change.provider.displayName) (backup: \(backup.lastPathComponent))."
            } else {
                hookStatusMessage = "\(verb) \(change.provider.displayName)."
            }
        } catch {
            hookErrorMessage = error.localizedDescription
        }
    }

    private func chooseSpritePackFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Import Sprite Pack"
        if panel.runModal() == .OK, let url = panel.url {
            if let pack = spriteManager.importPack(from: url) {
                coordinator.preferences.selectedCustomSpriteID = pack.manifest.id
            }
        }
    }

    private func handleSpritePackDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            Task { @MainActor in
                if let pack = spriteManager.importPack(from: url) {
                    coordinator.preferences.selectedCustomSpriteID = pack.manifest.id
                }
            }
        }
        return true
    }
}
