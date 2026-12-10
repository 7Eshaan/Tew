import Foundation

public enum BuiltInSpriteID: String, CaseIterable, Codable, Sendable, Identifiable {
    case cat
    case dog
    case bunny

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cat: "Miso · Cat"
        case .dog: "Biscuit · Dog"
        case .bunny: "Pudding · Bunny"
        }
    }

    public var tagline: String {
        switch self {
        case .cat: "Ginger loaf with sunshine stripes and a waggy tail"
        case .dog: "Floppy-eared ray of sunshine, always mid-wag"
        case .bunny: "Lavender daydreamer with sky-high ears"
        }
    }

    /// Legacy raw values (`sprout`/`pebble`/`dew`) decode to the new animals
    /// so existing users keep a pet instead of losing their preferences.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "cat", "sprout": self = .cat
        case "dog", "pebble": self = .dog
        case "bunny", "dew": self = .bunny
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown BuiltInSpriteID '\(raw)'"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum SoundPackID: String, CaseIterable, Codable, Sendable, Identifiable {
    case soft
    case mechanical
    case bubble
    case wood
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .soft: "Soft"
        case .mechanical: "Mechanical"
        case .bubble: "Bubble"
        case .wood: "Wood"
        case .custom: "Custom"
        }
    }
}

public enum SpritePackKind: String, Codable, Sendable {
    case frames
    case vector
}

public struct SpritePackFrames: Codable, Sendable, Equatable {
    public var idle: String
    public var tapLeft: String?
    public var tapRight: String?
    public var sleep: String?
    public var frenzy: String?
    public var happy: String?

    public init(
        idle: String,
        tapLeft: String? = nil,
        tapRight: String? = nil,
        sleep: String? = nil,
        frenzy: String? = nil,
        happy: String? = nil
    ) {
        self.idle = idle
        self.tapLeft = tapLeft
        self.tapRight = tapRight
        self.sleep = sleep
        self.frenzy = frenzy
        self.happy = happy
    }

    public var allReferencedPaths: [String] {
        [idle, tapLeft, tapRight, sleep, frenzy, happy].compactMap { $0 }
    }
}

public struct SpritePackVectorPalette: Codable, Sendable, Equatable {
    public var bodyHex: String
    public var outlineHex: String
    public var tuftHex: String
    public var blushHex: String
    public var bodyShape: String? // "cat", "dog", "bunny" (legacy: "drop"→cat, "pebble"→dog, "dew"→bunny)

    public init(
        bodyHex: String,
        outlineHex: String,
        tuftHex: String,
        blushHex: String = "#FF949E",
        bodyShape: String? = "cat"
    ) {
        self.bodyHex = bodyHex
        self.outlineHex = outlineHex
        self.tuftHex = tuftHex
        self.blushHex = blushHex
        self.bodyShape = bodyShape
    }
}

public struct SpritePackManifest: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var id: String
    public var name: String
    public var author: String?
    public var kind: SpritePackKind
    public var frames: SpritePackFrames?
    public var vector: SpritePackVectorPalette?

    public init(
        schemaVersion: Int = 1,
        id: String,
        name: String,
        author: String? = nil,
        kind: SpritePackKind,
        frames: SpritePackFrames? = nil,
        vector: SpritePackVectorPalette? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.author = author
        self.kind = kind
        self.frames = frames
        self.vector = vector
    }
}

public enum SpritePackValidationError: Error, LocalizedError, Equatable, Sendable {
    case notADirectory
    case missingManifest
    case manifestTooLarge
    case invalidManifestJSON(String)
    case unsupportedSchemaVersion(Int)
    case invalidPackID
    case invalidName
    case missingFramesSection
    case missingVectorSection
    case unsafeRelativePath(String)
    case fileNotFound(String)
    case unsupportedImageExtension(String)
    case imageTooLarge(String)
    case invalidHexColor(String)
    case executableContentRejected(String)

    public var errorDescription: String? {
        switch self {
        case .notADirectory: "Sprite pack must be a folder containing manifest.json."
        case .missingManifest: "Missing manifest.json inside sprite pack folder."
        case .manifestTooLarge: "manifest.json exceeds the 64 KB limit."
        case .invalidManifestJSON(let msg): "Invalid manifest.json: \(msg)"
        case .unsupportedSchemaVersion(let v): "Unsupported schemaVersion \(v); expected 1."
        case .invalidPackID: "Pack id must be 1–40 chars of [a-zA-Z0-9_-]."
        case .invalidName: "Pack name must be 1–32 non-empty characters."
        case .missingFramesSection: "Frame sprite packs must include a 'frames' object with 'idle'."
        case .missingVectorSection: "Vector sprite packs must include a 'vector' object."
        case .unsafeRelativePath(let p): "Unsafe or escaping relative path rejected: \(p)"
        case .fileNotFound(let p): "Referenced frame file not found: \(p)"
        case .unsupportedImageExtension(let ext): "Unsupported frame extension '.\(ext)'. Allowed: png, jpg, jpeg, tiff."
        case .imageTooLarge(let p): "Image file exceeds 2 MB limit: \(p)"
        case .invalidHexColor(let c): "Invalid hex color '\(c)' (expected #RRGGBB)."
        case .executableContentRejected(let f): "Potentially executable or script file rejected: \(f)"
        }
    }
}

public struct ValidatedSpritePack: Sendable, Equatable {
    public let manifest: SpritePackManifest
    public let rootDirectory: URL
    public let resolvedFrameURLs: [String: URL] // key: frame filename -> resolved file URL

    public init(manifest: SpritePackManifest, rootDirectory: URL, resolvedFrameURLs: [String: URL] = [:]) {
        self.manifest = manifest
        self.rootDirectory = rootDirectory
        self.resolvedFrameURLs = resolvedFrameURLs
    }
}

public enum SpritePackValidator {
    public static let maxManifestBytes = 64 * 1024
    public static let maxFrameBytes = 2 * 1024 * 1024
    public static let allowedImageExtensions: Set<String> = ["png", "jpg", "jpeg", "tiff"]
    private static let forbiddenExtensions: Set<String> = [
        "sh", "command", "zsh", "bash", "py", "rb", "js", "ts", "swift",
        "dylib", "bundle", "app", "scpt", "applescript", "exe", "pkg", "dmg", "html", "svg"
    ]

    public static func validate(folderURL: URL) throws -> ValidatedSpritePack {
        let canonicalRoot = folderURL.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: canonicalRoot.path, isDirectory: &isDir), isDir.boolValue else {
            throw SpritePackValidationError.notADirectory
        }

        // Reject any executable or script files anywhere at top level of the pack
        if let contents = try? FileManager.default.contentsOfDirectory(at: canonicalRoot, includingPropertiesForKeys: [.isExecutableKey]) {
            for item in contents {
                let ext = item.pathExtension.lowercased()
                if forbiddenExtensions.contains(ext) {
                    throw SpritePackValidationError.executableContentRejected(item.lastPathComponent)
                }
            }
        }

        let manifestURL = canonicalRoot.appendingPathComponent("manifest.json").resolvingSymlinksInPath()
        guard manifestURL.path.hasPrefix(canonicalRoot.path + "/"),
              FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw SpritePackValidationError.missingManifest
        }

        let manifestAttrs = try? FileManager.default.attributesOfItem(atPath: manifestURL.path)
        if let size = manifestAttrs?[.size] as? Int, size > maxManifestBytes {
            throw SpritePackValidationError.manifestTooLarge
        }

        let data = try Data(contentsOf: manifestURL)
        let manifest: SpritePackManifest
        do {
            manifest = try JSONDecoder().decode(SpritePackManifest.self, from: data)
        } catch {
            throw SpritePackValidationError.invalidManifestJSON(error.localizedDescription)
        }

        guard manifest.schemaVersion == 1 else {
            throw SpritePackValidationError.unsupportedSchemaVersion(manifest.schemaVersion)
        }

        let idRegex = /^[a-zA-Z0-9_-]{1,40}$/
        guard manifest.id.wholeMatch(of: idRegex) != nil else {
            throw SpritePackValidationError.invalidPackID
        }

        let trimmedName = manifest.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty && trimmedName.count <= 32 else {
            throw SpritePackValidationError.invalidName
        }

        var resolvedFrames: [String: URL] = [:]

        switch manifest.kind {
        case .frames:
            guard let frames = manifest.frames else {
                throw SpritePackValidationError.missingFramesSection
            }
            for relPath in frames.allReferencedPaths {
                let resolved = try validateSafeFramePath(relPath, root: canonicalRoot)
                resolvedFrames[relPath] = resolved
            }
        case .vector:
            guard let vec = manifest.vector else {
                throw SpritePackValidationError.missingVectorSection
            }
            for hex in [vec.bodyHex, vec.outlineHex, vec.tuftHex, vec.blushHex] {
                guard isValidHexColor(hex) else {
                    throw SpritePackValidationError.invalidHexColor(hex)
                }
            }
        }

        return ValidatedSpritePack(
            manifest: manifest,
            rootDirectory: canonicalRoot,
            resolvedFrameURLs: resolvedFrames
        )
    }

    private static func validateSafeFramePath(_ relPath: String, root: URL) throws -> URL {
        guard !relPath.isEmpty,
              !relPath.hasPrefix("/"),
              !relPath.hasPrefix("~"),
              !relPath.contains("\\"),
              !relPath.split(separator: "/").contains("..") else {
            throw SpritePackValidationError.unsafeRelativePath(relPath)
        }

        let candidate = root.appendingPathComponent(relPath).standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.path.hasPrefix(root.path + "/") else {
            throw SpritePackValidationError.unsafeRelativePath(relPath)
        }

        let ext = candidate.pathExtension.lowercased()
        guard allowedImageExtensions.contains(ext) else {
            throw SpritePackValidationError.unsupportedImageExtension(ext)
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue else {
            throw SpritePackValidationError.fileNotFound(relPath)
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: candidate.path)
        if let size = attrs?[.size] as? Int, size > maxFrameBytes {
            throw SpritePackValidationError.imageTooLarge(relPath)
        }

        return candidate
    }

    public static func isValidHexColor(_ hex: String) -> Bool {
        let pattern = /^#[0-9a-fA-F]{6}$/
        return hex.wholeMatch(of: pattern) != nil
    }
}
