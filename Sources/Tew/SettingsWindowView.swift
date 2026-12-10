import AppKit
import SwiftUI
import TewCore
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case customization = "Pet & Sprites"
    case sounds = "Sounds"
    case agents = "AI Agents"
    case motion = "Motion & Preview"

    var id: String { rawValue }
}

struct SettingsWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var spriteManager: SpritePackManager
    @ObservedObject var micMonitor: MicActivityMonitor
    @ObservedObject var soundEngine: SoundEngine
    @ObservedObject var loginService: LaunchAtLoginService
    @ObservedObject var updateChecker: UpdateChecker
    var onShowOnboarding: () -> Void

    @State private var selectedTab: SettingsTab = .customization
    @State private var isDropTargeted: Bool = false
    @State private var soundImportError: String?
    @State private var pendingHookChange: HookConfigFileChange?
    @State private var pendingIsRemoval: Bool = false
    @State private var hookStatusMessage: String?
    @State private var hookErrorMessage: String?

    var body: some View {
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
            case .sounds:
                soundsTab
            case .agents:
                agentsTab
            case .motion:
                AnimationPreviewWindowView(coordinator: coordinator, inputMonitor: inputMonitor)
            }

            Divider()

            HStack(spacing: 12) {
                Toggle("Launch at login", isOn: Binding(
                    get: { loginService.isEnabled },
                    set: { loginService.setEnabled($0) }
                ))
                .controlSize(.small)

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

    // MARK: - Tab 1: Pet & Sprites

    private var customizationTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary, lineWidth: 1))
                    PetLayerCanvasView(
                        coordinator: coordinator,
                        style: .fullColor,
                        forcedDarkAppearance: nil,
                        onTap: { coordinator.triggerPetted() }
                    )
                    .padding(8)
                }
                .frame(width: 210, height: 140)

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
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(sprite.displayName)
                                    .font(.callout.weight(.semibold))
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            Text(sprite.tagline)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isSelected ? 1.5 : 1)
                                )
                        )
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
                                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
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
                            .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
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
                        Text(msg).font(.caption).foregroundStyle(.green)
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

    // MARK: - Tab 2: Sounds

    private var soundsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle("Enable typing sounds", isOn: $coordinator.preferences.typingSoundsEnabled)
                    .toggleStyle(.switch)
                    .font(.headline)

                Spacer()

                if micMonitor.isMicrophoneInUse && coordinator.preferences.autoMuteWhenMicInUse {
                    Label("Auto-muted (Mic in use)", systemImage: "mic.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                        .foregroundStyle(.orange)
                } else {
                    Text("Global mute shortcut: ⌃⌥M")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            GroupBox("Sound Packs (Low-Latency Preloaded Buffers)") {
                VStack(spacing: 8) {
                    ForEach(SoundPackID.allCases) { pack in
                        HStack {
                            Button {
                                coordinator.preferences.selectedSoundPack = pack
                                soundEngine.previewPack(pack)
                            } label: {
                                HStack {
                                    Image(systemName: coordinator.preferences.selectedSoundPack == pack ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(coordinator.preferences.selectedSoundPack == pack ? Color.accentColor : .secondary)
                                    Text(pack.displayName)
                                        .font(.callout.weight(.medium))
                                    if pack == .custom {
                                        Text(coordinator.preferences.customSoundFileName ?? "No file imported")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            if pack == .custom {
                                Button("Import Clip…") {
                                    chooseCustomSoundFile()
                                }
                                .controlSize(.small)
                            }

                            Button("Preview") {
                                soundEngine.previewPack(pack)
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(6)
            }

            GroupBox("Playback & Privacy") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Volume")
                            .frame(width: 90, alignment: .leading)
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                        Slider(value: $coordinator.preferences.soundVolume, in: 0...1)
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        Text("\(Int(round(coordinator.preferences.soundVolume * 100)))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 40, alignment: .trailing)
                    }

                    Toggle("Slight pitch variation per keystroke", isOn: $coordinator.preferences.pitchVariationEnabled)
                    Toggle("Auto-mute automatically when microphone is in use", isOn: $coordinator.preferences.autoMuteWhenMicInUse)
                }
                .padding(6)
            }

            if let err = soundImportError {
                Text(err).font(.caption).foregroundStyle(.red)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    // MARK: - Tab 3: AI Agents

    private var agentsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle("Enable AI Agent Tracking", isOn: $coordinator.preferences.agentTrackingEnabled)
                    .toggleStyle(.switch)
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
                                        .background(Capsule().fill(installed ? Color.green.opacity(0.16) : Color.secondary.opacity(0.15)))
                                        .foregroundStyle(installed ? .green : .secondary)
                                }
                                Text(configURL.path)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { installed },
                                set: { wantInstall in
                                    if wantInstall {
                                        prepareHookChange(for: provider, remove: false)
                                    } else {
                                        // Remove cleanly when toggled off (with backup)
                                        do {
                                            let removal = try HookConfigMerger.previewRemove(for: provider)
                                            let backup = try HookConfigMerger.applyChange(removal, backupDirectory: TewStorage.hookBackupsDirectory())
                                            pendingHookChange = nil
                                            coordinator.refreshInstalledAgentHooks()
                                            hookStatusMessage = "Removed Tew hooks from \(removal.targetURL.lastPathComponent)" + (backup.map { " (backup: \($0.lastPathComponent))" } ?? "")
                                        } catch {
                                            hookErrorMessage = error.localizedDescription
                                        }
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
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
                Text(msg).font(.caption).foregroundStyle(.green)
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
        do {
            let backup = try HookConfigMerger.applyChange(change, backupDirectory: TewStorage.hookBackupsDirectory())
            pendingHookChange = nil
            coordinator.refreshInstalledAgentHooks()
            if !pendingIsRemoval && !coordinator.preferences.agentTrackingEnabled {
                coordinator.preferences.agentTrackingEnabled = true
            }
            if let backup {
                hookStatusMessage = "Updated \(change.targetURL.lastPathComponent) (backup: \(backup.lastPathComponent))."
            } else {
                hookStatusMessage = "Updated \(change.targetURL.lastPathComponent)."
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

    private func chooseCustomSoundFile() {
        soundImportError = nil
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio]
        panel.prompt = "Import Key Sound"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let name = try soundEngine.importCustomSound(from: url)
                coordinator.preferences.customSoundFileName = name
                coordinator.preferences.selectedSoundPack = .custom
                soundEngine.previewPack(.custom)
            } catch {
                soundImportError = error.localizedDescription
            }
        }
    }
}
