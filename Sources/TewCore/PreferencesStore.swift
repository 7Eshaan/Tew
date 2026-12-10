import Foundation

public struct TewPreferences: Codable, Sendable, Equatable {
    public var petName: String = "Tew"
    public var showWPMInMenuBar: Bool = false
    public var typingSoundsEnabled: Bool = false
    public var agentTrackingEnabled: Bool = false
    public var sleepTimeoutSeconds: TimeInterval = 120.0

    public init(
        petName: String = "Tew",
        showWPMInMenuBar: Bool = false,
        typingSoundsEnabled: Bool = false,
        agentTrackingEnabled: Bool = false,
        sleepTimeoutSeconds: TimeInterval = 120.0
    ) {
        self.petName = petName
        self.showWPMInMenuBar = showWPMInMenuBar
        self.typingSoundsEnabled = typingSoundsEnabled
        self.agentTrackingEnabled = agentTrackingEnabled
        self.sleepTimeoutSeconds = sleepTimeoutSeconds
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
