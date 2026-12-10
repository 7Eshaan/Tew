import AppKit
import SwiftUI
import TewCore
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable {
    case customization = "Pet & Sprites"
    case sounds = "Sounds"
    case motion = "Motion & Preview"

    var id: String { rawValue }
}

struct SettingsWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @ObservedObject var inputMonitor: InputMonitorService
    @ObservedObject var spriteManager: SpritePackManager
    @ObservedObject var micMonitor: MicActivityMonitor
    @ObservedObject var soundEngine: SoundEngine

    @State private var selectedTab: SettingsTab = .customization
    @State private var isDropTargeted: Bool = false
    @State private var soundImportError: String?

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
            case .motion:
                AnimationPreviewWindowView(coordinator: coordinator, inputMonitor: inputMonitor)
            }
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
