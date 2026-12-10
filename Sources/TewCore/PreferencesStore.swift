import Foundation

public struct TewPreferences: Codable, Sendable, Equatable {
    public var petName: String = "Tew"
    public var showWPMInMenuBar: Bool = false
    public var typingSoundsEnabled: Bool = false
    public var agentTrackingEnabled: Bool = false
    public var sleepTimeoutSeconds: TimeInterval = 120.0

    // Milestone 3: Customization & Sounds
    public var selectedBuiltInSprite: BuiltInSpriteID = .sprout
    public var selectedCustomSpriteID: String? = nil
    public var selectedSoundPack: SoundPackID = .soft
    public var soundVolume: Double = 0.65
    public var pitchVariationEnabled: Bool = true
    public var autoMuteWhenMicInUse: Bool = true
    public var customSoundFileName: String? = nil
    public var hasCompletedOnboarding: Bool = false

    public init(
        petName: String = "Tew",
        showWPMInMenuBar: Bool = false,
        typingSoundsEnabled: Bool = false,
        agentTrackingEnabled: Bool = false,
        sleepTimeoutSeconds: TimeInterval = 120.0,
        selectedBuiltInSprite: BuiltInSpriteID = .sprout,
        selectedCustomSpriteID: String? = nil,
        selectedSoundPack: SoundPackID = .soft,
        soundVolume: Double = 0.65,
        pitchVariationEnabled: Bool = true,
        autoMuteWhenMicInUse: Bool = true,
        customSoundFileName: String? = nil,
        hasCompletedOnboarding: Bool = false
    ) {
        self.petName = petName
        self.showWPMInMenuBar = showWPMInMenuBar
        self.typingSoundsEnabled = typingSoundsEnabled
        self.agentTrackingEnabled = agentTrackingEnabled
        self.sleepTimeoutSeconds = sleepTimeoutSeconds
        self.selectedBuiltInSprite = selectedBuiltInSprite
        self.selectedCustomSpriteID = selectedCustomSpriteID
        self.selectedSoundPack = selectedSoundPack
        self.soundVolume = soundVolume
        self.pitchVariationEnabled = pitchVariationEnabled
        self.autoMuteWhenMicInUse = autoMuteWhenMicInUse
        self.customSoundFileName = customSoundFileName
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        petName = try c.decodeIfPresent(String.self, forKey: .petName) ?? "Tew"
        showWPMInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showWPMInMenuBar) ?? false
        typingSoundsEnabled = try c.decodeIfPresent(Bool.self, forKey: .typingSoundsEnabled) ?? false
        agentTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .agentTrackingEnabled) ?? false
        sleepTimeoutSeconds = try c.decodeIfPresent(TimeInterval.self, forKey: .sleepTimeoutSeconds) ?? 120.0
        selectedBuiltInSprite = try c.decodeIfPresent(BuiltInSpriteID.self, forKey: .selectedBuiltInSprite) ?? .sprout
        selectedCustomSpriteID = try c.decodeIfPresent(String.self, forKey: .selectedCustomSpriteID)
        selectedSoundPack = try c.decodeIfPresent(SoundPackID.self, forKey: .selectedSoundPack) ?? .soft
        soundVolume = try c.decodeIfPresent(Double.self, forKey: .soundVolume) ?? 0.65
        pitchVariationEnabled = try c.decodeIfPresent(Bool.self, forKey: .pitchVariationEnabled) ?? true
        autoMuteWhenMicInUse = try c.decodeIfPresent(Bool.self, forKey: .autoMuteWhenMicInUse) ?? true
        customSoundFileName = try c.decodeIfPresent(String.self, forKey: .customSoundFileName)
        hasCompletedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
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

    public static func customSoundsDirectory() -> URL {
        let dir = appSupportDirectory().appendingPathComponent("CustomSounds", isDirectory: true)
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

    public static func loadStats(from directory: URL? = nil) -> PersistedTypingStats {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("stats.json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(PersistedTypingStats.self, from: data) else {
            return PersistedTypingStats()
        }
        return decoded
    }

    public static func saveStats(_ stats: PersistedTypingStats, to directory: URL? = nil) {
        let url = (directory ?? appSupportDirectory()).appendingPathComponent("stats.json")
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
              let decoded = try? JSONDecoder().decode(TewPreferences.self, from: data) else {
            return TewPreferences()
        }
        return decoded
    }

    public static func savePreferences(_ prefs: TewPreferences, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(prefs) else { return }
        defaults.set(data, forKey: "tew.preferences.v1")
    }
}
