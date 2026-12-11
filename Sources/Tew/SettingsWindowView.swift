import AppKit
import SwiftUI
import TewCore
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case customization = "Pet & Sprites"
    case agents = "AI Agents"
    case motion = "Motion & Preview"

    var id: String { rawValue }
}

struct SettingsWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var spriteManager: SpritePackManager
    @ObservedObject var loginService: LaunchAtLoginService
    @ObservedObject var updateChecker: UpdateChecker
    var onShowOnboarding: () -> Void

    init(
        coordinator: PetCoordinator,
        inputMonitor: InputMonitorService,
        spriteManager: SpritePackManager,
        loginService: LaunchAtLoginService,
        updateChecker: UpdateChecker,
        onShowOnboarding: @escaping () -> Void,
        initialTab: SettingsTab = .customization
    ) {
        self.coordinator = coordinator
        self.inputMonitor = inputMonitor
        self.spriteManager = spriteManager
        self.loginService = loginService
        self.updateChecker = updateChecker
        self.onShowOnboarding = onShowOnboarding
        _selectedTab = State(initialValue: initialTab)
    }

    @State private var selectedTab: SettingsTab = .customization
    @State private var isDropTargeted: Bool = false
    @State private var pendingHookChange: HookConfigFileChange?
    @State private var pendingIsRemoval: Bool = false
    @State private var hookStatusMessage: String?
    @State private var hookErrorMessage: String?

    var body: some View {
        ZStack {
        TewBackground()
        VStack(spacing: 0) {
            tabBar
                .padding(.horizontal, 16)
                .padding(.top, 34)
                .padding(.bottom, 10)

            switch selectedTab {
            case .customization:
                customizationTab
            case .agents:
                agentsTab
            case .motion:
                AnimationPreviewWindowView(coordinator: coordinator, inputMonitor: inputMonitor)
            }

            Rectangle()
                .fill(TewTheme.creme.opacity(0.08))
                .frame(height: 1)

            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    TewSwitch(isOn: Binding(
                        get: { loginService.isEnabled },
                        set: { loginService.setEnabled($0) }
                    ), accessibilityLabelText: "Launch at login")
                    Text("Launch at login")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                        .lineLimit(1)
                }

                if loginService.requiresApproval {
                    Button("Approve in Settings") {
                        loginService.openLoginItemsSettings()
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                }

                Spacer()

                Text(updateChecker.statusMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(TewTheme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if updateChecker.availableDownloadURL != nil {
                    Button("Download Update") {
                        updateChecker.openDownloadPage()
                    }
                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                }

                Button(updateChecker.isChecking ? "Checking…" : "Check for Updates") {
                    updateChecker.checkForUpdates()
                }
                .disabled(updateChecker.isChecking)
                .buttonStyle(TewSecondaryButtonStyle(compact: true))

                Button("Welcome Tour") {
                    onShowOnboarding()
                }
                .buttonStyle(TewSecondaryButtonStyle(compact: true))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 680)
        }
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
    }

    /// Island-style tab bar: pills on a hairline tile, accent only on the
    /// selected pill's stroke — no system segmented control.
    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? TewTheme.cardFillStrong : Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isSelected ? TewTheme.accent.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(TewTheme.creme.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1)
                )
        )
    }

    // MARK: - Tab 1: Pet & Sprites

    private var customizationTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                TewTile(radius: 20, fill: TewTheme.creme.opacity(0.05), stroke: TewTheme.creme.opacity(0.14)) {
                    PetLayerCanvasView(
                        coordinator: coordinator,
                        style: .fullColor,
                        forcedDarkAppearance: true,
                        onTap: { coordinator.triggerPetted() }
                    )
                    .padding(8)
                }
                .frame(width: 210, height: 132)

                VStack(alignment: .leading, spacing: 10) {
                    TewSectionLabel("Name")
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(TewTextFieldStyle())
                        .frame(width: 220)

                    HStack(spacing: 8) {
                        Button("Tap Left") { coordinator.triggerTap(isLeft: true) }
                        Button("Tap Right") { coordinator.triggerTap(isLeft: false) }
                        Button("Pet") { coordinator.triggerPetted() }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))

                    Text("Switch sprites below with live preview.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(TewTheme.textTertiary)
                }
                Spacer()
            }

            TewSectionLabel("Built-in Sprites")

            HStack(spacing: 10) {
                ForEach(BuiltInSpriteID.allCases) { sprite in
                    let isSelected = coordinator.preferences.selectedCustomSpriteID == nil && coordinator.preferences.selectedBuiltInSprite == sprite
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
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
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

            // Custom Sprite Packs + Drag & Drop
            VStack(alignment: .leading, spacing: 8) {
                TewSectionLabel("Custom Sprite Packs")
                Text("manifest.json + PNG frames or vector colors")
                    .font(.system(size: 11.5))
                    .foregroundStyle(TewTheme.textTertiary)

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
                            .foregroundStyle(isDropTargeted ? TewTheme.accent : TewTheme.creme.opacity(0.3))
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isDropTargeted ? TewTheme.creme.opacity(0.08) : Color.clear)
                            )

                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.plus")
                                .font(.title2)
                                .foregroundStyle(TewTheme.textSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Drop a sprite pack folder here")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Validated safely (PNG/JPG/TIFF frames or JSON vector palette; no executable code).")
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
                    .frame(height: 64)
                    .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                        handleSpritePackDrop(providers)
                    }

                    if let msg = spriteManager.lastImportMessage {
                        Text(msg).font(.system(size: 11.5)).foregroundStyle(TewTheme.textPrimary)
                    }
                    if let err = spriteManager.lastImportError {
                        Text(err).font(.system(size: 11.5)).foregroundStyle(.red.opacity(0.85))
                    }
                }
                .padding(12)
                }
            }
        }
        .padding(16)
    }

    // MARK: - Tab 2: AI Agents

    private var agentsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            TewTile {
                HStack(spacing: 10) {
                    TewIconChip(systemImage: "cpu", isActive: coordinator.preferences.agentTrackingEnabled, size: 32)
                    Text("Enable AI Agent Tracking")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                    Spacer()
                    Text("Official lifecycle hooks · Never reads prompts or code")
                        .font(.system(size: 11.5))
                        .foregroundStyle(TewTheme.textTertiary)
                    TewSwitch(isOn: $coordinator.preferences.agentTrackingEnabled, accessibilityLabelText: "Enable AI Agent Tracking")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            TewSectionLabel("Supported Tools — backup + safe non-blocking merge")

            TewTile {
                VStack(spacing: 0) {
                    ForEach(AgentProvider.allCases) { provider in
                        let installed = coordinator.installedAgentHooks.contains(provider)
                        let configURL = HookConfigMerger.defaultConfigURL(for: provider)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(provider.displayName)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    Text(installed ? "Installed" : "Not Installed")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(installed ? TewTheme.accent.opacity(0.16) : TewTheme.creme.opacity(0.08)))
                                        .foregroundStyle(installed ? TewTheme.accent : TewTheme.textTertiary)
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
                                    if wantInstall {
                                        prepareHookChange(for: provider, remove: false)
                                    } else {
                                        // Same exact-diff confirmation as install:
                                        // removal is only applied (with backup) from
                                        // the "Remove Hooks" button in the preview below.
                                        prepareHookChange(for: provider, remove: true)
                                    }
                                }
                            ), accessibilityLabelText: "\(provider.displayName) hooks")
                        }
                        .padding(.vertical, 7)

                        if provider != AgentProvider.allCases.last {
                            Divider().overlay(TewTheme.creme.opacity(0.06))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
            }

            if let change = pendingHookChange {
                TewSectionLabel(pendingIsRemoval ? "Confirm Hook Removal — \(change.provider.displayName)" : "Confirm Exact File Changes — \(change.provider.displayName)")

                TewTile {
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
                            VStack(alignment: .leading, spacing: 2) {
                                TewSectionLabel("Before")
                                ScrollView {
                                    Text(change.originalContent)
                                        .font(.system(size: 10, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: 110)
                                .padding(6)
                                .foregroundStyle(TewTheme.textSecondary)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(red: 0.02, green: 0.02, blue: 0.02))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1)
                                        )
                                )
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                TewSectionLabel("After")
                                ScrollView {
                                    Text(change.proposedContent)
                                        .font(.system(size: 10, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: 110)
                                .padding(6)
                                .foregroundStyle(TewTheme.textSecondary)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(red: 0.02, green: 0.02, blue: 0.02))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(TewTheme.creme.opacity(0.12), lineWidth: 1)
                                        )
                                )
                            }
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
                TewSectionLabel("Preview Agent States")

                TewTile {
                    HStack(spacing: 8) {
                        Button("Working (Laptop)") { coordinator.simulateAgentState(.working) }
                        Button("Needs You (Wave + Dot)") { coordinator.simulateAgentState(.needsYou) }
                        Button("Done (Celebrate)") { coordinator.simulateAgentState(.done) }
                        Button("Idle") { coordinator.simulateAgentState(.idle) }
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let msg = hookStatusMessage {
                Text(msg).font(.system(size: 11.5)).foregroundStyle(TewTheme.textPrimary)
            }
            if let err = hookErrorMessage {
                Text(err).font(.system(size: 11.5)).foregroundStyle(.red.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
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
            let verb = wasRemoval ? "Removed Tew hooks from" : "Updated"
            if let backup {
                hookStatusMessage = "\(verb) \(change.targetURL.lastPathComponent) (backup: \(backup.lastPathComponent))."
            } else {
                hookStatusMessage = "\(verb) \(change.targetURL.lastPathComponent)."
            }
        } catch {
            hookErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Import Helpers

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
