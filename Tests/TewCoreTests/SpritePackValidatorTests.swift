import Foundation
import Testing
@testable import TewCore

@Suite("Sprite Pack Validation & Security")
struct SpritePackValidatorTests {
    private func makeTempDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TewPackTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Validates a clean vector sprite pack")
    func validVectorPack() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manifest = SpritePackManifest(
            schemaVersion: 1,
            id: "blueberry_mochi",
            name: "Blueberry Mochi",
            kind: .vector,
            vector: SpritePackVectorPalette(
                bodyHex: "#DDE8FF",
                outlineHex: "#1F2A44",
                tuftHex: "#5B8DEF"
            )
        )
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: dir.appendingPathComponent("manifest.json"))

        let validated = try SpritePackValidator.validate(folderURL: dir)
        #expect(validated.manifest.id == "blueberry_mochi")
        #expect(validated.manifest.kind == .vector)
    }

    @Test("Rejects path traversal escaping pack directory")
    func rejectsPathTraversal() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manifest = SpritePackManifest(
            schemaVersion: 1,
            id: "bad-pack",
            name: "Bad Pack",
            kind: .frames,
            frames: SpritePackFrames(idle: "../secret.png")
        )
        try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))

        #expect(throws: SpritePackValidationError.unsafeRelativePath("../secret.png")) {
            _ = try SpritePackValidator.validate(folderURL: dir)
        }
    }

    @Test("Rejects symlink escaping pack directory")
    func rejectsEscapingSymlink() throws {
        let dir = try makeTempDir()
        let outside = try makeTempDir()
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: outside)
        }

        let targetFile = outside.appendingPathComponent("outside.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: targetFile)
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("idle.png"), withDestinationURL: targetFile)

        let manifest = SpritePackManifest(
            schemaVersion: 1,
            id: "sym-pack",
            name: "Sym Pack",
            kind: .frames,
            frames: SpritePackFrames(idle: "idle.png")
        )
        try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))

        #expect(throws: SpritePackValidationError.unsafeRelativePath("idle.png")) {
            _ = try SpritePackValidator.validate(folderURL: dir)
        }
    }

    @Test("Rejects executable or script files in sprite pack folder")
    func rejectsExecutableContent() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manifest = SpritePackManifest(
            schemaVersion: 1,
            id: "script-pack",
            name: "Script Pack",
            kind: .vector,
            vector: SpritePackVectorPalette(bodyHex: "#FFFFFF", outlineHex: "#000000", tuftHex: "#00FF00")
        )
        try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))
        try "echo pwned".write(to: dir.appendingPathComponent("install.sh"), atomically: true, encoding: .utf8)

        #expect(throws: SpritePackValidationError.executableContentRejected("install.sh")) {
            _ = try SpritePackValidator.validate(folderURL: dir)
        }
    }

    @Test("Rejects invalid hex color and invalid pack id")
    func rejectsInvalidMetadata() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manifest = SpritePackManifest(
            schemaVersion: 1,
            id: "bad id with spaces",
            name: "Bad",
            kind: .vector,
            vector: SpritePackVectorPalette(bodyHex: "#FFFFFF", outlineHex: "#000000", tuftHex: "#00FF00")
        )
        try JSONEncoder().encode(manifest).write(to: dir.appendingPathComponent("manifest.json"))

        #expect(throws: SpritePackValidationError.invalidPackID) {
            _ = try SpritePackValidator.validate(folderURL: dir)
        }
    }
}
