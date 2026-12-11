import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShareDayWindowView: View {
    @ObservedObject var coordinator: PetCoordinator
    @State private var renderedImage: NSImage?
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isExporting: Bool = false

    private var cardData: ShareCardData {
        let stats = coordinator.keystrokeSnapshot
        return ShareCardData(
            petName: coordinator.preferences.petName,
            spriteSelection: coordinator.activeSpriteSelection,
            totalKeystrokes: stats.totalKeystrokes,
            keystrokesToday: stats.keystrokesToday,
            bestBurstKPM: stats.bestBurstKPM,
            agentSecondsToday: coordinator.agentSnapshot.totalAgentSecondsToday,
            streakDays: stats.currentStreakDays,
            downloadURLString: "https://github.com/7Eshaan/Tew"
        )
    }

    var body: some View {
        ZStack {
        TewBackground()
        VStack(alignment: .leading, spacing: 14) {
            if let img = renderedImage {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 640)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            }

            HStack(spacing: 10) {
                Button {
                    copyImageAndOpenXDraft()
                } label: {
                    Label("Copy Card & Draft X Post", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)

                Button("Copy Image") {
                    copyImageToClipboard()
                }

                Button("Save PNG…") {
                    savePNG()
                }

                Spacer()

                Button("Export GIF…") {
                    exportGIF()
                }
                .disabled(isExporting)

                Button("Export Video (.mp4)…") {
                    exportMP4()
                }
                .disabled(isExporting)
            }

            if let statusMessage {
                Text(statusMessage).font(.caption).foregroundStyle(.green)
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(18)
        }
        .frame(width: 676)
        .preferredColorScheme(.dark)
        .tint(TewTheme.accent)
        .onAppear {
            renderShareCard()
        }
    }

    private func renderShareCard() {
        let data = cardData
        let petImg = PetSnapshotRenderer.renderPetImage(selection: data.spriteSelection)
        let renderer = ImageRenderer(content: ShareCardCanvas(data: data, petImage: petImg))
        renderer.scale = 2.0
        renderedImage = renderer.nsImage
    }

    private func copyImageToClipboard() {
        if renderedImage == nil { renderShareCard() }
        guard let img = renderedImage else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        statusMessage = "Share card copied to clipboard."
    }

    private func copyImageAndOpenXDraft() {
        copyImageToClipboard()
        if let url = cardData.xPostDraftURL {
            NSWorkspace.shared.open(url)
            statusMessage = "Copied image & opened X post draft (nothing posted automatically)."
        }
    }

    private func savePNG() {
        if renderedImage == nil { renderShareCard() }
        guard let img = renderedImage,
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Tew-\(coordinator.preferences.petName).png"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try png.write(to: url, options: .atomic)
                statusMessage = "Saved PNG to \(url.lastPathComponent)."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func exportGIF() {
        errorMessage = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.gif]
        panel.nameFieldStringValue = "Tew-\(coordinator.preferences.petName).gif"
        if panel.runModal() == .OK, let url = panel.url {
            isExporting = true
            let selection = coordinator.activeSpriteSelection
            Task {
                do {
                    try await PetSnapshotRenderer.exportTypingGIF(selection: selection, to: url)
                    statusMessage = "Exported looping GIF to \(url.lastPathComponent)."
                } catch {
                    errorMessage = error.localizedDescription
                }
                isExporting = false
            }
        }
    }

    private func exportMP4() {
        errorMessage = nil
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "Tew-\(coordinator.preferences.petName).mp4"
        if panel.runModal() == .OK, let url = panel.url {
            isExporting = true
            let selection = coordinator.activeSpriteSelection
            let name = coordinator.preferences.petName
            Task {
                do {
                    try await PetSnapshotRenderer.exportTypingVideo(selection: selection, petName: name, to: url)
                    statusMessage = "Exported MP4 video to \(url.lastPathComponent)."
                } catch {
                    errorMessage = error.localizedDescription
                }
                isExporting = false
            }
        }
    }
}
