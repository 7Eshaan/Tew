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
            Picker("", selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            switch selectedTab {
            case .customization:
                customizationTab
            case .agents:
                agentsTab
            case .motion:
                AnimationPreviewWindowView(coordinator: coordinator, inputMonitor: inputMonitor)
            }

            Divider()

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    TewSwitch(isOn: Binding(
                        get: { loginService.isEnabled },
                        set: { loginService.setEnabled($0) }
                    ), accessibilityLabelText: "Launch at login")
                    Text("Launch at login")
                }

                if loginService.requiresApproval {
                    Button("Approve in Settings") {
                        loginService.openLoginItemsSettings()
                    }
                    .controlSize(.mini)
                }

                Spacer()

                Text(updateChecker.statusMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if updateChecker.availableDownloadURL != nil {
                    Button("Download Update") {
                        updateChecker.openDownloadPage()
                    }
                    .controlSize(.small)
                }

                Button(updateChecker.isChecking ? "Checking…" : "Check for Updates") {
                    updateChecker.checkForUpdates()
                }
                .disabled(updateChecker.isChecking)
                .controlSize(.small)

                Button("Welcome Tour") {
                    onShowOnboarding()
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 680)
        }
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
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
                    Text("Name")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    TextField("Pet name", text: $coordinator.preferences.petName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)

                    HStack(spacing: 12) {
                        Button("Tap Left") { coordinator.triggerTap(isLeft: true) }
                        Button("Tap Right") { coordinator.triggerTap(isLeft: false) }
                        Button("Pet") { coordinator.triggerPetted() }
                    }
                    .controlSize(.small)

                    Text("Switch sprites below with live preview.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text("Built-in Sprites")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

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
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text(sprite.tagline)
                                    .font(.caption2)
                                    .foregroundStyle(TewTheme.creme.opacity(0.55))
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
            GroupBox("Custom Sprite Packs (manifest.json + PNG frames or vector colors)") {
                VStack(alignment: .leading, spacing: 10) {
                    if !spriteManager.installedPacks.isEmpty {
                        ForEach(spriteManager.installedPacks, id: \.manifest.id) { pack in
                            let isSelected = coordinator.preferences.selectedCustomSpriteID == pack.manifest.id
                            HStack {
                                Button {
                                    coordinator.preferences.selectedCustomSpriteID = pack.manifest.id
                                } label: {
                                    HStack {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(isSelected ? TewTheme.accent : .secondary)
                                        Text(pack.manifest.name)
                                            .font(.callout.weight(.medium))
                                        Text("(\(pack.manifest.kind.rawValue))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
                            }
                        }
                    }

                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                            .foregroundStyle(isDropTargeted ? TewTheme.accent : Color.secondary.opacity(0.4))
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isDropTargeted ? TewTheme.creme.opacity(0.08) : Color.clear)
                            )

                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.plus")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Drop a sprite pack folder here")
                                    .font(.callout.weight(.medium))
                                Text("Validated safely (PNG/JPG/TIFF frames or JSON vector palette; no executable code).")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Choose Folder…") {
                                chooseSpritePackFolder()
                            }
                            .controlSize(.small)
                        }
                        .padding(12)
                    }
                    .frame(height: 64)
                    .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                        handleSpritePackDrop(providers)
                    }

                    if let msg = spriteManager.lastImportMessage {
                        Text(msg).font(.caption).foregroundStyle(TewTheme.textPrimary)
                    }
                    if let err = spriteManager.lastImportError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(6)
            }
        }
        .padding(16)
    }

    // MARK: - Tab 2: AI Agents

    private var agentsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TewSwitch(isOn: $coordinator.preferences.agentTrackingEnabled, accessibilityLabelText: "Enable AI Agent Tracking")
                Text("Enable AI Agent Tracking")
                    .font(.headline)
                Spacer()
                Text("Official lifecycle hooks · Never reads prompts or code")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GroupBox("Supported Tools (Backup + Safe Non-Blocking Merge)") {
                VStack(spacing: 10) {
                    ForEach(AgentProvider.allCases) { provider in
                        let installed = coordinator.installedAgentHooks.contains(provider)
                        let configURL = HookConfigMerger.defaultConfigURL(for: provider)

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(provider.displayName)
                                        .font(.callout.weight(.semibold))
                                    Text(installed ? "Installed" : "Not Installed")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(installed ? TewTheme.creme.opacity(0.16) : Color.secondary.opacity(0.15)))
                                        .foregroundStyle(installed ? .white : .secondary)
                                }
                                Text(configURL.path)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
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
                    }
                }
                .padding(6)
            }

            if let change = pendingHookChange {
                GroupBox(pendingIsRemoval ? "Confirm Hook Removal (\(change.provider.displayName))" : "Confirm Exact File Changes (\(change.provider.displayName))") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(change.summary)
                            .font(.caption)
                        if change.existedBefore && !pendingIsRemoval {
                            Text("Backup will be saved to: \(TewStorage.hookBackupsDirectory().path)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Before").font(.caption2.bold()).foregroundStyle(.secondary)
                                ScrollView {
                                    Text(change.originalContent)
                                        .font(.system(size: 10, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: 110)
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("After").font(.caption2.bold()).foregroundStyle(.secondary)
                                ScrollView {
                                    Text(change.proposedContent)
                                        .font(.system(size: 10, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(height: 110)
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                            }
                        }

                        HStack {
                            Button(pendingIsRemoval ? "Remove Hooks" : "Backup & Install") {
                                applyPendingHookChange(change)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button("Cancel") {
                                pendingHookChange = nil
                                pendingIsRemoval = false
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(6)
                }
            } else {
                GroupBox("Preview Agent States") {
                    HStack(spacing: 8) {
                        Button("Working (Laptop)") { coordinator.simulateAgentState(.working) }
                        Button("Needs You (Wave + Dot)") { coordinator.simulateAgentState(.needsYou) }
                        Button("Done (Celebrate)") { coordinator.simulateAgentState(.done) }
                        Button("Idle") { coordinator.simulateAgentState(.idle) }
                    }
                    .controlSize(.small)
                    .padding(6)
                }
            }

            if let msg = hookStatusMessage {
                Text(msg).font(.caption).foregroundStyle(TewTheme.textPrimary)
            }
            if let err = hookErrorMessage {
                Text(err).font(.caption).foregroundStyle(.red)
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
