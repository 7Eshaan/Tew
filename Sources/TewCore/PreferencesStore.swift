import Foundation

public struct TewPreferences: Codable, Sendable, Equatable {
    public var petName: String = "Tew"
    public var showKeystrokeCountInMenuBar: Bool = false
    public var agentTrackingEnabled: Bool = false
    public var sleepTimeoutSeconds: TimeInterval = 120.0

    // Milestone 3: Customization
    public var selectedBuiltInSprite: BuiltInSpriteID = .cat
    public var selectedCustomSpriteID: String? = nil
    public var hasCompletedOnboarding: Bool = false

    // Motion & preview tuning (persisted so slider choices survive relaunch;
    // nil overrides mean "follow the system setting").
    public var motionTuning: MotionTuning = .default
    public var overrideReduceMotion: Bool? = nil
    public var overrideLowPowerMode: Bool? = nil

    /// Custom UI accent as `#RRGGBB`; nil means the default golden crème.
    public var accentColorHex: String? = nil

    public init(
        petName: String = "Tew",
        showKeystrokeCountInMenuBar: Bool = false,
        agentTrackingEnabled: Bool = false,
        sleepTimeoutSeconds: TimeInterval = 120.0,
        selectedBuiltInSprite: BuiltInSpriteID = .cat,
        selectedCustomSpriteID: String? = nil,
        hasCompletedOnboarding: Bool = false,
        motionTuning: MotionTuning = .default,
        overrideReduceMotion: Bool? = nil,
        overrideLowPowerMode: Bool? = nil,
        accentColorHex: String? = nil
    ) {
        self.petName = petName
        self.showKeystrokeCountInMenuBar = showKeystrokeCountInMenuBar
        self.agentTrackingEnabled = agentTrackingEnabled
        self.sleepTimeoutSeconds = sleepTimeoutSeconds
        self.selectedBuiltInSprite = selectedBuiltInSprite
        self.selectedCustomSpriteID = selectedCustomSpriteID
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.motionTuning = motionTuning
        self.overrideReduceMotion = overrideReduceMotion
        self.overrideLowPowerMode = overrideLowPowerMode
        self.accentColorHex = accentColorHex
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        petName = try c.decodeIfPresent(String.self, forKey: .petName) ?? "Tew"
        showKeystrokeCountInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showKeystrokeCountInMenuBar) ?? false
        agentTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .agentTrackingEnabled) ?? false
        sleepTimeoutSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .sleepTimeoutSeconds) ?? 120.0
        selectedBuiltInSprite = try c.decodeIfPresent(BuiltInSpriteID.self, forKey: .selectedBuiltInSprite) ?? .cat
        selectedCustomSpriteID = try c.decodeIfPresent(String.self, forKey: .selectedCustomSpriteID)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        motionTuning = try c.decodeIfPresent(MotionTuning.self, forKey: .motionTuning) ?? .default
        overrideReduceMotion = try c.decodeIfPresent(Bool.self, forKey: .overrideReduceMotion)
        overrideLowPowerMode = try c.decodeIfPresent(Bool.self, forKey: .overrideLowPowerMode)
        accentColorHex = try c.decodeIfPresent(String.self, forKey: .accentColorHex)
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
