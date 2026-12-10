import AppKit
import Foundation
import ImageIO
import TewCore

enum SpriteSelection: Equatable, Sendable {
    case builtIn(BuiltInSpriteID)
    case custom(ValidatedSpritePack)
}

@MainActor
final class SpritePackManager: ObservableObject {
    @Published private(set) var installedPacks: [ValidatedSpritePack] = []
    @Published private(set) var lastImportMessage: String?
    @Published private(set) var lastImportError: String?

    init() {
        reloadPacks()
    }

    func reloadPacks() {
        let dir = TewStorage.spritePacksDirectory()
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            installedPacks = []
            return
        }

        var loaded: [ValidatedSpritePack] = []
        for folder in children {
            if let pack = try? SpritePackValidator.validate(folderURL: folder) {
                loaded.append(pack)
            }
        }
        installedPacks = loaded.sorted { $0.manifest.name.localizedCaseInsensitiveCompare($1.manifest.name) == .orderedAscending }
    }

    @discardableResult
    func importPack(from folderURL: URL) -> ValidatedSpritePack? {
        lastImportError = nil
        lastImportMessage = nil

        let accessing = folderURL.startAccessingSecurityScopedResource()
        defer {
            if accessing { folderURL.stopAccessingSecurityScopedResource() }
        }

        do {
            let validated = try SpritePackValidator.validate(folderURL: folderURL)
            let destDir = TewStorage.spritePacksDirectory().appendingPathComponent(validated.manifest.id, isDirectory: true)
            if FileManager.default.fileExists(atPath: destDir.path) {
                try FileManager.default.removeItem(at: destDir)
            }
            try FileManager.default.copyItem(at: validated.rootDirectory, to: destDir)

            let reloaded = try SpritePackValidator.validate(folderURL: destDir)
            reloadPacks()
            lastImportMessage = "Imported \"\(reloaded.manifest.name)\""
            return reloaded
        } catch {
            lastImportError = error.localizedDescription
            return nil
        }
    }

    func removePack(id: String) {
        let destDir = TewStorage.spritePacksDirectory().appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.removeItem(at: destDir)
        reloadPacks()
    }

    func pack(withID id: String?) -> ValidatedSpritePack? {
        guard let id else { return nil }
        return installedPacks.first { $0.manifest.id == id }
    }

    /// Safely decodes an image via ImageIO with size limits (no executable/script decoding).
    nonisolated static func loadSafeCGImage(at url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              data.count <= SpritePackValidator.maxFrameBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        guard cgImage.width <= 1024 && cgImage.height <= 1024 else {
            return nil
        }
        return cgImage
    }
}
