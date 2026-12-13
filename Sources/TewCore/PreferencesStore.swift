import Foundation

public enum TewThemePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case obsidianCreme
    case pureMono
    case matcha
    case amber

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .obsidianCreme: "Obsidian Crème"
        case .pureMono: "Pure Mono"
        case .matcha: "Matcha"
        case .amber: "Amber"
        }
    }
}

public struct TewPreferences: Codable, Sendable, Equatable {
    public var petName: String = "Tew"
    public var showKeystrokeCountInMenuBar: Bool = false
    /// Providers whose circular 5h usage ring is pinned directly in the macOS menu bar
    /// (independent of `showKeystrokeCountInMenuBar` — works alongside or without it).
    public var menuBarUsageProviders: Set<AgentProvider> = []
    /// Local 5h & weekly AI usage limits (ON by default, requires zero hooks).
    public var showUsageLimits: Bool = true
    /// Optional lifecycle hooks for live pet reactions (laptop, wave, celebrate).
    public var agentTrackingEnabled: Bool = false
    public var agentAlertSoundEnabled: Bool = false
    public var monochromeMenuBar: Bool = false
    public var sleepTimeoutSeconds: TimeInterval = 120.0

    // Customization
    public var selectedBuiltInSprite: BuiltInSpriteID = .cat
    public var selectedCustomSpriteID: String? = nil
    public var hasCompletedOnboarding: Bool = false
    public var themePreset: TewThemePreset = .obsidianCreme

    public init(
        petName: String = "Tew",
        showKeystrokeCountInMenuBar: Bool = false,
        menuBarUsageProviders: Set<AgentProvider> = [],
        showUsageLimits: Bool = true,
        agentTrackingEnabled: Bool = false,
        agentAlertSoundEnabled: Bool = false,
        monochromeMenuBar: Bool = false,
        sleepTimeoutSeconds: TimeInterval = 120.0,
        selectedBuiltInSprite: BuiltInSpriteID = .cat,
        selectedCustomSpriteID: String? = nil,
        hasCompletedOnboarding: Bool = false,
        themePreset: TewThemePreset = .obsidianCreme
    ) {
        self.petName = petName
        self.showKeystrokeCountInMenuBar = showKeystrokeCountInMenuBar
        self.menuBarUsageProviders = menuBarUsageProviders
        self.showUsageLimits = showUsageLimits
        self.agentTrackingEnabled = agentTrackingEnabled
        self.agentAlertSoundEnabled = agentAlertSoundEnabled
        self.monochromeMenuBar = monochromeMenuBar
        self.sleepTimeoutSeconds = sleepTimeoutSeconds
        self.selectedBuiltInSprite = selectedBuiltInSprite
        self.selectedCustomSpriteID = selectedCustomSpriteID
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.themePreset = themePreset
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        petName = try c.decodeIfPresent(String.self, forKey: .petName) ?? "Tew"
        showKeystrokeCountInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showKeystrokeCountInMenuBar) ?? false
        menuBarUsageProviders = try c.decodeIfPresent(Set<AgentProvider>.self, forKey: .menuBarUsageProviders) ?? []
        showUsageLimits = try c.decodeIfPresent(Bool.self, forKey: .showUsageLimits) ?? true
        agentTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .agentTrackingEnabled) ?? false
        agentAlertSoundEnabled = try c.decodeIfPresent(Bool.self, forKey: .agentAlertSoundEnabled) ?? false
        monochromeMenuBar = try c.decodeIfPresent(Bool.self, forKey: .monochromeMenuBar) ?? false
        sleepTimeoutSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .sleepTimeoutSeconds) ?? 120.0
        selectedBuiltInSprite = try c.decodeIfPresent(BuiltInSpriteID.self, forKey: .selectedBuiltInSprite) ?? .cat
        selectedCustomSpriteID = try c.decodeIfPresent(String.self, forKey: .selectedCustomSpriteID)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        themePreset = try c.decodeIfPresent(TewThemePreset.self, forKey: .themePreset) ?? .obsidianCreme
    }
}

public enum TewStorage {
    public static func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Tew", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func spritePacksDirectory() -> URL {
        let dir = appSupportDirectory().appendingPathComponent("SpritePacks", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func hookBackupsDirectory() -> URL {
        let dir = appSupportDirectory().appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func installedHookHelperURL() -> URL {
        appSupportDirectory().appendingPathComponent("tew-hook")
    }

    /// Loads aggregate keystroke counts. Also purges the obsolete legacy
    /// typing-stats file from the pre-keystroke-counter era, if present.
    public static func loadKeystrokeStats(from directory: URL? = nil) -> PersistedKeystrokeStats {
        let dir = directory ?? appSupportDirectory()
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("stats.json"))
        let url = dir.appendingPathComponent("keystroke_stats.json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PersistedKeystrokeStats.self, from: data) else {
            return PersistedKeystrokeStats()
        }
        return decoded
    }

    public static func saveKeystrokeStats(_ stats: PersistedKeystrokeStats, to directory: URL? = nil) {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("keystroke_stats.json")
        guard let data = try? JSONEncoder().encode(stats) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func loadAgentDailySeconds(from directory: URL? = nil) -> [String: TimeInterval] {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("agent_stats.json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else {
            return [:]
        }
        return decoded
    }

    public static func saveAgentDailySeconds(_ daily: [String: TimeInterval], to directory: URL? = nil) {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("agent_stats.json")
        guard let data = try? JSONEncoder().encode(daily) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func loadAgentUsageSnapshots(from directory: URL? = nil) -> [AgentUsageSnapshot] {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("agent_usage.json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([AgentUsageSnapshot].self, from: data) else {
            return []
        }
        return decoded
    }

    public static func saveAgentUsageSnapshots(_ snapshots: [AgentUsageSnapshot], to directory: URL? = nil) {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("agent_usage.json")
        guard let data = try? JSONEncoder().encode(snapshots) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func loadPreferences(from defaults: UserDefaults = .standard) -> TewPreferences {
        guard let data = defaults.data(forKey: "tew.preferences.v1"),
              var decoded = try? JSONDecoder().decode(TewPreferences.self, from: data) else {
            return TewPreferences()
        }
        // Recover from smoke-test pollution (`--verify-sleep` previously persisted 2.0s)
        if decoded.sleepTimeoutSeconds < 5.0 {
            decoded.sleepTimeoutSeconds = 120.0
        }
        return decoded
    }

    public static func savePreferences(_ prefs: TewPreferences, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        defaults.set(data, forKey: "tew.preferences.v1")
    }
}
