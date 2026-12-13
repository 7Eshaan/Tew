import AppKit
import SwiftUI
import TewCore
import UniformTypeIdentifiers

// MARK: - Pet & Look Tab

struct IslandPetTab: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var spriteManager: SpritePackManager

    @State private var isDropTargeted: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Live animation tester
            HStack(spacing: 6) {
                Button("Tap L") { coordinator.triggerTap(isLeft: true) }
                Button("Tap R") { coordinator.triggerTap(isLeft: false) }
                Button("Pet ♥") { coordinator.triggerPetted() }
                Button("Sleep") { coordinator.sleepNow() }
            }
            .buttonStyle(TewSecondaryButtonStyle(compact: true))
            .frame(maxWidth: .infinity, alignment: .leading)

            // Built-in Companions
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Companions")
                HStack(spacing: 8) {
                    ForEach(BuiltInSpriteID.allCases) { sprite in
                        let isSelected = coordinator.preferences.selectedCustomSpriteID == nil
                            && coordinator.preferences.selectedBuiltInSprite == sprite
                        Button {
                            coordinator.preferences.selectedCustomSpriteID = nil
                            coordinator.preferences.selectedBuiltInSprite = sprite
                            coordinator.triggerTap(isLeft: true)
                        } label: {
                            TewGridTile(isSelected: isSelected) {
                                VStack(spacing: 3) {
                                    PetLayerCanvasView(
                                        coordinator: coordinator,
                                        style: .fullColor,
                                        forcedDarkAppearance: true,
                                        forcedSelection: .builtIn(sprite)
                                    )
                                    .frame(height: 46)
                                    Text(sprite.displayName)
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                        .lineLimit(1)
                                }
                                .padding(7)
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Curated Theme Presets
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Theme")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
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
                                    .frame(width: 11, height: 11)
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                                Text(preset.displayName)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .foregroundStyle(isSelected ? TewTheme.textPrimary : TewTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(isSelected ? TewTheme.cardFillStrong : Color.white.opacity(0.035))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(isSelected ? TewTheme.accent.opacity(0.75) : Color.white.opacity(0.09), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Menu Bar Appearance
            TewTile {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Adaptive monochrome menu bar")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("Matches native macOS icons; keeps alerts amber.")
                                .font(.system(size: 10))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Spacer()
                        TewSwitch(isOn: $coordinator.preferences.monochromeMenuBar, accessibilityLabelText: "Adaptive monochrome menu bar")
                    }

                    Divider().overlay(Color.white.opacity(0.06))

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Pin keystrokes in menu bar")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("Displays your all-time count beside the pet.")
                                .font(.system(size: 10))
                                .foregroundStyle(TewTheme.textTertiary)
                        }
                        Spacer()
                        TewSwitch(isOn: $coordinator.preferences.showKeystrokeCountInMenuBar, accessibilityLabelText: "Pin keystrokes in menu bar")
                    }

                    Divider().overlay(Color.white.opacity(0.06))

                    VStack(alignment: .leading, spacing: 7) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Pin agent usage rings")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Text("Show 5h rings beside or without the keystroke count.")
                                .font(.system(size: 10))
                                .foregroundStyle(TewTheme.textTertiary)
                        }

                        HStack(spacing: 6) {
                            ForEach([AgentProvider.claudeCode, .codex, .antigravity]) { provider in
                                let isPinned = coordinator.preferences.menuBarUsageProviders.contains(provider)
                                let brand = TewTheme.providerColor(for: provider)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        if isPinned {
                                            coordinator.preferences.menuBarUsageProviders.remove(provider)
                                        } else {
                                            coordinator.preferences.menuBarUsageProviders.insert(provider)
                                            if !coordinator.preferences.showUsageLimits {
                                                coordinator.preferences.showUsageLimits = true
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        ProviderBrandIcon(provider: provider, size: 12)
                                        Text(shortName(for: provider))
                                            .font(.system(size: 11, weight: isPinned ? .semibold : .medium, design: .rounded))
                                            .foregroundStyle(isPinned ? TewTheme.textPrimary : TewTheme.textSecondary)
                                        if isPinned {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(brand)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(isPinned ? brand.opacity(0.16) : Color.white.opacity(0.04))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(isPinned ? brand.opacity(0.55) : Color.white.opacity(0.09), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(11)
            }

            // Custom Sprite Packs
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Custom Sprite Packs")
                TewTile {
                    VStack(alignment: .leading, spacing: 8) {
                        if !spriteManager.installedPacks.isEmpty {
                            ForEach(spriteManager.installedPacks, id: \.manifest.id) { pack in
                                let isSelected = coordinator.preferences.selectedCustomSpriteID == pack.manifest.id
                                HStack {
                                    Button {
                                        coordinator.preferences.selectedCustomSpriteID = pack.manifest.id
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.caption)
                                                .foregroundStyle(isSelected ? TewTheme.accent : TewTheme.textTertiary)
                                            Text(pack.manifest.name)
                                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                                .foregroundStyle(TewTheme.textPrimary)
                                            Text("(\(pack.manifest.kind.rawValue))")
                                                .font(.system(size: 10))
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
                                        Image(systemName: "trash").font(.caption2)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(TewTheme.textTertiary)
                                }
                            }
                            Divider().overlay(Color.white.opacity(0.06))
                        }

                        HStack(spacing: 10) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 15))
                                .foregroundStyle(isDropTargeted ? TewTheme.accent : TewTheme.textSecondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Drop sprite pack folder")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("manifest.json + PNG frames or colors")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            Button("Choose…") { chooseSpritePackFolder() }
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }
                        .padding(8)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
                                .foregroundStyle(isDropTargeted ? TewTheme.accent : Color.white.opacity(0.18))
                        )
                        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                            handleSpritePackDrop(providers)
                        }

                        if let msg = spriteManager.lastImportMessage {
                            Text(msg).font(.system(size: 10.5)).foregroundStyle(TewTheme.mintLive)
                        }
                        if let err = spriteManager.lastImportError {
                            Text(err).font(.system(size: 10.5)).foregroundStyle(.red.opacity(0.85))
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private func shortName(for provider: AgentProvider) -> String {
        switch provider {
        case .claudeCode: "Claude"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "AGY"
        case .opencode: "OpenCode"
        }
    }

    private func chooseSpritePackFolder() {
        coordinator.isPresentingModalPanel = true
        defer {
            NSApp.activate(ignoringOtherApps: true)
            coordinator.isPresentingModalPanel = false
        }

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

// MARK: - AI Agents & Usage Limits Tab

struct IslandAgentsTab: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var usageMonitor: AgentUsageMonitor

    @State private var pendingChange: HookConfigFileChange?
    @State private var pendingIsRemoval: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var hooksSectionExpanded: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // PRIMARY: Local 5h & Weekly Usage Limits (ON by default, zero hooks needed)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TewSectionLabel("Usage Limits (5h & Weekly)")
                    Spacer()
                    Button(usageMonitor.isPreviewing ? "Clear Preview" : "Preview Rings") {
                        usageMonitor.togglePreview()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(TewTheme.accent)
                }

                TewTile {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Track local 5h & weekly limits")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("100% local · zero Keychain, cookies, or network")
                                    .font(.system(size: 10))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            TewSwitch(isOn: $coordinator.preferences.showUsageLimits, accessibilityLabelText: "Track usage limits")
                        }
                        .padding(.vertical, 8)

                        Divider().overlay(Color.white.opacity(0.06))

                        // Codex: Zero-config automatic local session log reader
                        HStack(spacing: 9) {
                            ProviderBrandBadge(provider: .codex, size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text("Codex")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    brandPill("Automatic", color: TewTheme.providerColor(for: .codex))
                                }
                                Text(usageSummaryText(for: .codex) ?? "Reads ~/.codex/sessions locally")
                                    .font(.system(size: 10))
                                    .foregroundStyle(TewTheme.textTertiary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                usageMonitor.refreshNow()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(TewTheme.textSecondary)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.white.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .help("Refresh local Codex usage")
                        }
                        .padding(.vertical, 8)

                        Divider().overlay(Color.white.opacity(0.06))

                        // Claude Code & Antigravity: official statusLine bridges
                        ForEach([AgentProvider.claudeCode, AgentProvider.antigravity]) { provider in
                            let installed = coordinator.installedUsageBridges.contains(provider)
                            let brand = TewTheme.providerColor(for: provider)

                            HStack(spacing: 9) {
                                ProviderBrandBadge(provider: provider, size: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(provider.displayName)
                                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(TewTheme.textPrimary)
                                        if installed {
                                            brandPill("statusLine", color: brand)
                                        }
                                    }
                                    Text(usageSummaryText(for: provider) ?? "Official statusLine · preserves existing")
                                        .font(.system(size: 10))
                                        .foregroundStyle(TewTheme.textTertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                TewSwitch(isOn: Binding(
                                    get: { installed },
                                    set: { wantInstall in
                                        prepareUsageBridgeChange(for: provider, remove: !wantInstall)
                                    }
                                ), accessibilityLabelText: "\(provider.displayName) usage limit bridge")
                            }
                            .padding(.vertical, 8)

                            if provider == .claudeCode {
                                Divider().overlay(Color.white.opacity(0.06))
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        Text("Cursor & OpenCode don't write local 5h/weekly quota files — Tew never extracts auth tokens or Keychain secrets.")
                            .font(.system(size: 9.5))
                            .foregroundStyle(TewTheme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 7)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 3)
                }
            }

            // Inline Before/After Diff Confirmation Card
            if let change = pendingChange {
                diffConfirmationCard(change)
            }

            if let msg = statusMessage {
                Text(msg).font(.system(size: 10.5)).foregroundStyle(TewTheme.mintLive)
            }
            if let err = errorMessage {
                Text(err).font(.system(size: 10.5)).foregroundStyle(.red.opacity(0.85))
            }

            // MENU BAR RINGS: Per-provider toggles (work alongside or without keystroke count)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TewSectionLabel("Menu Bar Rings")
                    Spacer()
                    let pinnedCount = coordinator.preferences.menuBarUsageProviders.count
                    if pinnedCount > 0 {
                        Text("\(pinnedCount) pinned")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(TewTheme.accent)
                    }
                }

                TewTile {
                    VStack(spacing: 0) {
                        ForEach([AgentProvider.claudeCode, .codex, .antigravity]) { provider in
                            let isPinned = coordinator.preferences.menuBarUsageProviders.contains(provider)
                            let brand = TewTheme.providerColor(for: provider)

                            HStack(spacing: 9) {
                                ProviderBrandBadge(provider: provider, size: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 6) {
                                        Text(provider.displayName)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .foregroundStyle(TewTheme.textPrimary)
                                        if isPinned {
                                            brandPill("Menu Bar", color: brand)
                                        }
                                    }
                                    Text(usageSummaryText(for: provider) ?? "Ring fills automatically once usage is reported")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(TewTheme.textTertiary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                TewSwitch(
                                    isOn: menuBarRingBinding(for: provider),
                                    accessibilityLabelText: "Show \(provider.displayName) usage ring in menu bar"
                                )
                            }
                            .padding(.vertical, 7)

                            Divider().overlay(Color.white.opacity(0.05))
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Show keystroke count alongside")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text("Toggle off to show only the pet & usage rings in menu bar")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            TewSwitch(
                                isOn: $coordinator.preferences.showKeystrokeCountInMenuBar,
                                accessibilityLabelText: "Show keystroke count alongside usage rings in menu bar"
                            )
                        }
                        .padding(.vertical, 8)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 2)
                }
            }

            // SECONDARY (OPTIONAL): Live Pet Reactions via Lifecycle Hooks
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                        hooksSectionExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        TewSectionLabel("Optional · Live Pet Reactions (Hooks)")
                        Spacer()
                        Text(coordinator.installedAgentHooks.isEmpty ? "Off" : "\(coordinator.installedAgentHooks.count) connected")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(TewTheme.textTertiary)
                        Image(systemName: hooksSectionExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(TewTheme.textTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if hooksSectionExpanded {
                    TewTile {
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("React to agent sessions")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    Text("Laptop & coding glasses, amber wave on Needs You")
                                        .font(.system(size: 10))
                                        .foregroundStyle(TewTheme.textTertiary)
                                }
                                Spacer()
                                TewSwitch(isOn: $coordinator.preferences.agentTrackingEnabled, accessibilityLabelText: "Enable hook reactions")
                            }
                            .padding(.vertical, 8)

                            Divider().overlay(Color.white.opacity(0.06))

                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Gentle alert chime")
                                        .font(.system(size: 12, weight: .medium, design: .rounded))
                                        .foregroundStyle(TewTheme.textPrimary)
                                    Text("Soft chime on Needs You & Done (typing stays silent)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(TewTheme.textTertiary)
                                }
                                Spacer()
                                TewSwitch(isOn: $coordinator.preferences.agentAlertSoundEnabled, accessibilityLabelText: "Gentle agent chime")
                            }
                            .padding(.vertical, 8)

                            Divider().overlay(Color.white.opacity(0.06))

                            ForEach(AgentProvider.allCases) { provider in
                                let installed = coordinator.installedAgentHooks.contains(provider)
                                let detected = coordinator.detectedAgentProviders.contains(provider)
                                let brand = TewTheme.providerColor(for: provider)

                                HStack(spacing: 9) {
                                    ProviderBrandBadge(provider: provider, size: 24)
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 5) {
                                            Text(provider.displayName)
                                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                                .foregroundStyle(TewTheme.textPrimary)
                                            if installed {
                                                brandPill("Connected", color: brand)
                                            } else if detected {
                                                brandPill("Detected", color: TewTheme.mintLive)
                                            }
                                        }
                                        Text(HookConfigMerger.defaultConfigURL(for: provider).lastPathComponent)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(TewTheme.textTertiary)
                                    }
                                    Spacer()
                                    TewSwitch(isOn: Binding(
                                        get: { installed },
                                        set: { wantInstall in
                                            prepareHookChange(for: provider, remove: !wantInstall)
                                        }
                                    ), accessibilityLabelText: "\(provider.displayName) lifecycle hooks")
                                }
                                .padding(.vertical, 6)

                                if provider != AgentProvider.allCases.last {
                                    Divider().overlay(Color.white.opacity(0.05))
                                }
                            }

                            Divider().overlay(Color.white.opacity(0.06))

                            HStack(spacing: 6) {
                                Button("Laptop") { coordinator.simulateAgentState(.working) }
                                Button("Wave !") { coordinator.simulateAgentState(.needsYou) }
                                Button("Done") { coordinator.simulateAgentState(.done) }
                                Button("Idle") { coordinator.simulateAgentState(.idle) }
                            }
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 3)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .onAppear {
            coordinator.refreshInstalledAgentHooks()
            if coordinator.preferences.agentTrackingEnabled || !coordinator.installedAgentHooks.isEmpty {
                hooksSectionExpanded = true
            }
        }
    }

    private func menuBarRingBinding(for provider: AgentProvider) -> Binding<Bool> {
        Binding(
            get: { coordinator.preferences.menuBarUsageProviders.contains(provider) },
            set: { enabled in
                if enabled {
                    coordinator.preferences.menuBarUsageProviders.insert(provider)
                    if !coordinator.preferences.showUsageLimits {
                        coordinator.preferences.showUsageLimits = true
                    }
                } else {
                    coordinator.preferences.menuBarUsageProviders.remove(provider)
                }
            }
        )
    }

    private func usageSummaryText(for provider: AgentProvider) -> String? {
        guard let snap = usageMonitor.snapshots.first(where: { $0.provider == provider }) else { return nil }
        let now = Date().timeIntervalSince1970
        var parts: [String] = []
        if let f = snap.fiveHour {
            parts.append("5h \(Int(round(f.effectiveUsedPercent(at: now))))%")
        }
        if let w = snap.weekly {
            parts.append("Wk \(Int(round(w.effectiveUsedPercent(at: now))))%")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func brandPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }

    private func diffConfirmationCard(_ change: HookConfigFileChange) -> some View {
        TewTile(stroke: TewTheme.providerColor(for: change.provider).opacity(0.55)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    ProviderBrandBadge(provider: change.provider, size: 22)
                    Text(pendingIsRemoval ? "Remove \(change.provider.displayName)" : "Confirm \(change.provider.displayName) Update")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(TewTheme.textPrimary)
                }

                Text(change.summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(TewTheme.textSecondary)

                VStack(alignment: .leading, spacing: 4) {
                    TewSectionLabel("After (backup saved automatically)")
                    ScrollView {
                        Text(change.proposedContent)
                            .font(.system(size: 9.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 86)
                    .padding(6)
                    .foregroundStyle(TewTheme.textSecondary)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color(red: 0.02, green: 0.02, blue: 0.024))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    )
                }

                HStack(spacing: 8) {
                    Button(pendingIsRemoval ? "Remove" : "Backup & Install") {
                        applyPendingChange(change)
                    }
                    .buttonStyle(TewPrimaryButtonStyle(compact: true))

                    Button("Cancel") {
                        pendingChange = nil
                        pendingIsRemoval = false
                    }
                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                }
            }
            .padding(11)
        }
    }

    private func prepareUsageBridgeChange(for provider: AgentProvider, remove: Bool) {
        errorMessage = nil
        statusMessage = nil
        do {
            if remove {
                pendingChange = try HookConfigMerger.previewRemoveUsageBridge(for: provider)
                pendingIsRemoval = true
            } else {
                let helperPath = coordinator.resolvedHookExecutablePath()
                pendingChange = try HookConfigMerger.previewInstallUsageBridge(for: provider, hookExecutablePath: helperPath)
                pendingIsRemoval = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareHookChange(for provider: AgentProvider, remove: Bool) {
        errorMessage = nil
        statusMessage = nil
        do {
            if remove {
                pendingChange = try HookConfigMerger.previewRemove(for: provider)
                pendingIsRemoval = true
            } else {
                let helperPath = coordinator.resolvedHookExecutablePath()
                pendingChange = try HookConfigMerger.previewInstall(for: provider, hookExecutablePath: helperPath)
                pendingIsRemoval = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyPendingChange(_ change: HookConfigFileChange) {
        errorMessage = nil
        let wasRemoval = pendingIsRemoval
        let isStatusLine = change.proposedContent.contains(HookConfigMerger.statusLineMarker)
            || change.originalContent.contains(HookConfigMerger.statusLineMarker)
        do {
            let backup = try HookConfigMerger.applyChange(change, backupDirectory: TewStorage.hookBackupsDirectory())
            pendingChange = nil
            pendingIsRemoval = false
            coordinator.refreshInstalledAgentHooks()
            if !wasRemoval {
                if isStatusLine {
                    coordinator.preferences.showUsageLimits = true
                } else {
                    coordinator.preferences.agentTrackingEnabled = true
                }
            }
            let verb = wasRemoval ? "Removed from" : "Updated"
            if let backup {
                statusMessage = "\(verb) \(change.provider.displayName) (backup: \(backup.lastPathComponent))."
            } else {
                statusMessage = "\(verb) \(change.provider.displayName)."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - System Tab

struct IslandSystemTab: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var loginService: LaunchAtLoginService
    @ObservedObject var updateChecker: UpdateChecker
    var onShowOnboarding: () -> Void
    var onCheckMenuBarVisibility: () -> Void

    @State private var confirmResetCounter: Bool = false
    @State private var visibilityMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Keystroke Counter & Reset
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Keystroke Counter & Privacy")
                TewTile {
                    VStack(spacing: 9) {
                        HStack(spacing: 9) {
                            TewIconChip(
                                systemImage: inputMonitor.isCountingActive ? "checkmark.shield.fill" : "keyboard",
                                isActive: inputMonitor.isCountingActive,
                                activeColor: TewTheme.mintLive,
                                size: 28
                            )
                            VStack(alignment: .leading, spacing: 1) {
                                Text(inputMonitor.isCountingActive
                                     ? "Keystroke Counter Active"
                                     : (inputMonitor.mode == .needsRelaunch ? "Relaunch to Activate Counter" : "Keystroke Counter Paused"))
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(TewTheme.textPrimary)
                                Text(inputMonitor.mode == .needsRelaunch && !inputMonitor.isCountingActive
                                     ? "Relaunch Tew, or re-toggle in System Settings after a rebuild."
                                     : "Counts key-downs only · never inspects or stores typed text.")
                                    .font(.system(size: 10))
                                    .foregroundStyle(TewTheme.textTertiary)
                            }
                            Spacer()
                            if !inputMonitor.isCountingActive {
                                if inputMonitor.mode == .needsRelaunch || inputMonitor.mode == .promptSuppressedFallback {
                                    HStack(spacing: 5) {
                                        Button("Settings") { inputMonitor.openInputMonitoringSettings() }
                                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                        Button("Relaunch") { inputMonitor.relaunchApp() }
                                            .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                    }
                                } else {
                                    Button("Enable") { inputMonitor.requestInputMonitoring() }
                                        .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                }
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack {
                            Text("Reset keystroke counter")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Spacer()
                            if confirmResetCounter {
                                HStack(spacing: 6) {
                                    Button("Cancel") { confirmResetCounter = false }
                                        .buttonStyle(TewSecondaryButtonStyle(compact: true))
                                    Button("Confirm") {
                                        coordinator.resetKeystrokeCounter()
                                        confirmResetCounter = false
                                    }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                                }
                            } else {
                                Button("Reset") { confirmResetCounter = true }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                        }
                    }
                    .padding(11)
                }
            }

            // Behavior
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Behavior")
                TewTile {
                    VStack(spacing: 9) {
                        HStack {
                            Text("Launch at login")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Spacer()
                            if loginService.requiresApproval {
                                Button("Approve") { loginService.openLoginItemsSettings() }
                                    .buttonStyle(TewSecondaryButtonStyle(compact: true))
                            }
                            TewSwitch(isOn: Binding(
                                get: { loginService.isEnabled },
                                set: { loginService.setEnabled($0) }
                            ), accessibilityLabelText: "Launch at login")
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack {
                            Text("Sleep after")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Spacer()
                            HStack(spacing: 4) {
                                ForEach([(30.0, "30s"), (60.0, "1m"), (120.0, "2m"), (300.0, "5m")], id: \.0) { seconds, label in
                                    let active = abs(coordinator.preferences.sleepTimeoutSeconds - seconds) < 1
                                    Button(label) {
                                        coordinator.preferences.sleepTimeoutSeconds = seconds
                                    }
                                    .font(.system(size: 11, weight: active ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(active ? Color.black : TewTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(active ? TewTheme.accent : Color.white.opacity(0.06))
                                    )
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack {
                            Text("Global shortcut")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(TewTheme.textPrimary)
                            Spacer()
                            Text("⌃ ⌥ T")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(TewTheme.textPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.08)))
                        }
                    }
                    .padding(11)
                }
            }

            // Updates & Help
            VStack(alignment: .leading, spacing: 6) {
                TewSectionLabel("Updates & Tour")
                TewTile {
                    VStack(spacing: 9) {
                        HStack(spacing: 8) {
                            Text(updateChecker.statusMessage)
                                .font(.system(size: 11))
                                .foregroundStyle(TewTheme.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if updateChecker.availableDownloadURL != nil {
                                Button("Download") { updateChecker.openDownloadPage() }
                                    .buttonStyle(TewPrimaryButtonStyle(compact: true))
                            }
                            Button(updateChecker.isChecking ? "Checking…" : "Check") {
                                updateChecker.checkForUpdates()
                            }
                            .disabled(updateChecker.isChecking)
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))
                        }

                        Divider().overlay(Color.white.opacity(0.06))

                        HStack(spacing: 8) {
                            Button("Check Menu Bar") {
                                if let issue = coordinator.menuBar.detectVisibilityIssue() {
                                    visibilityMessage = issue
                                    onCheckMenuBarVisibility()
                                } else {
                                    visibilityMessage = "Menu bar icon is visible."
                                }
                            }
                            .buttonStyle(TewSecondaryButtonStyle(compact: true))

                            Button("Welcome Tour", action: onShowOnboarding)
                                .buttonStyle(TewSecondaryButtonStyle(compact: true))

                            Spacer()
                        }

                        if let visibilityMessage {
                            Text(visibilityMessage)
                                .font(.system(size: 10))
                                .foregroundStyle(TewTheme.textTertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(11)
                }
            }
        }
    }
}
