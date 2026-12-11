import Foundation

/// The kind of keyboard event an observation came from.
/// Only `.keyDown` observations are ever counted; the other cases exist so
/// the filtering rules are explicit and unit-testable without a real event tap.
public enum KeystrokeEventKind: String, Sendable, CaseIterable {
    case keyDown
    case keyUp
    case flagsChanged // modifier-only events (Command, Shift, Control, Option, ...)
}

/// One system-observed keyboard event, reduced to the minimum needed for counting.
/// Carries no character, keycode, or text information — ever.
public struct KeystrokeObservation: Sendable, Equatable {
    public let kind: KeystrokeEventKind
    /// Wall-clock time of the event (seconds since 1970). Used for KPM windows and daily rollover.
    public let timestamp: TimeInterval
    /// True when macOS delivered this as an autorepeat key-down. Repeats count as keystrokes.
    public let isRepeat: Bool
    /// Monotonically increasing source sequence number. When present, observations
    /// whose sequence has already been processed are ignored (duplicate prevention).
    public let sequence: UInt64?

    public init(kind: KeystrokeEventKind, timestamp: TimeInterval, isRepeat: Bool = false, sequence: UInt64? = nil) {
        self.kind = kind
        self.timestamp = timestamp
        self.isRepeat = isRepeat
        self.sequence = sequence
    }
}

/// Pure counting filter. Event acquisition (the CGEventTap mask in the app layer)
/// and this filter together guarantee: key-down events count (including key
/// repeats and editing/navigation keys), key-up and modifier-only events do not.
public enum KeystrokeEventFilter {
    public static func shouldCount(_ observation: KeystrokeObservation) -> Bool {
        observation.kind == .keyDown
    }
}

/// What to do when the system disables an event tap. Pure policy, used by the
/// macOS acquisition layer and unit-tested independently of any real tap.
public enum EventTapInterruption: Sendable {
    case timeout
    case disabledByUserInput
}

public enum EventTapRecoveryAction: Sendable, Equatable {
    case reEnableTap
    case tearDownTap
}

public enum KeystrokeTapRecovery {
    public static func action(for interruption: EventTapInterruption) -> EventTapRecoveryAction {
        switch interruption {
        case .timeout:
            return .reEnableTap
        case .disabledByUserInput:
            return .tearDownTap
        }
    }
}

public enum KeystrokeIngestResult: Sendable, Equatable {
    case ignored
    case counted
    case countedNewPersonalBest
}

/// Aggregate-only persisted state. No raw events, timestamps, or sequences are stored.
public struct PersistedKeystrokeStats: Codable, Sendable, Equatable {
    public var totalKeystrokes: Int64
    public var dailyKeystrokes: [String: Int] // "YYYY-MM-DD" -> count
    public var bestBurstKPM: Double

    public init(totalKeystrokes: Int64 = 0, dailyKeystrokes: [String: Int] = [:], bestBurstKPM: Double = 0.0) {
        self.totalKeystrokes = totalKeystrokes
        self.dailyKeystrokes = dailyKeystrokes
        self.bestBurstKPM = bestBurstKPM
    }
}

public struct KeystrokeSnapshot: Sendable, Equatable {
    /// All-time counted keystrokes (persisted total + this session).
    public let totalKeystrokes: Int64
    public let keystrokesToday: Int
    /// Keystrokes counted since this counter was created.
    public let sessionKeystrokes: Int64
    /// Keystrokes in the trailing 60-second window. Nil while counting is inactive.
    public let liveKPM: Double?
    /// Best 5-second burst rate ever counted, expressed in KPM. Nil until a qualifying burst.
    public let bestBurstKPM: Double?
    public let currentStreakDays: Int
    /// True only while a precise event source (the listen-only CGEventTap) is delivering events.
    public let countingActive: Bool
    public let hasAnyActivity: Bool
}

/// Counts keystrokes from observed key-down events.
///
/// Counting is deliberately strict: records are accepted only while counting is
/// active (i.e. the precise CGEventTap source is running). There is no fallback
/// estimator — when permission is unavailable the counter stays inactive and
/// ingestion is ignored, and the snapshot communicates that to the UI.
///
/// Thread-safe: all mutable state is protected by a single lock, so the event
/// acquisition layer may ingest from any thread.
public final class KeystrokeCounter: @unchecked Sendable {
    public static let kpmWindowSeconds: TimeInterval = 60.0
    public static let burstWindowSeconds: TimeInterval = 5.0
    public static let burstMinimumKeystrokes: Int = 25
    public static let burstMinimumKPM: Double = 300.0
    public static let burstPersonalBestMarginKPM: Double = 12.0
    public static let burstPersonalBestCooldownSeconds: TimeInterval = 15.0
    public static let streakMinimumKeystrokes: Int = 25

    private let lock = NSLock()
    private var totalKeystrokes: Int64
    private var dailyKeystrokes: [String: Int]
    private var bestBurstKPM: Double
    private var sessionKeystrokes: Int64 = 0
    private var countingActive: Bool = false
    private var lastSequence: UInt64 = 0
    /// In-memory trailing timestamps (last 60s) used only for live KPM / burst math; never persisted.
    private var recentTimestamps: [TimeInterval] = []
    private var lastPersonalBestTriggerTime: TimeInterval = -100
    private var calendar: Calendar

    public init(persisted: PersistedKeystrokeStats = PersistedKeystrokeStats(), calendar: Calendar = .current) {
        self.calendar = calendar
        self.totalKeystrokes = persisted.totalKeystrokes
        self.dailyKeystrokes = persisted.dailyKeystrokes
        self.bestBurstKPM = persisted.bestBurstKPM
    }

    /// Activates or deactivates counting. Deactivation (permission denied/revoked,
    /// tap torn down) makes subsequent ingestion a no-op until reactivation.
    public func setCountingActive(_ active: Bool) {
        lock.lock()
        defer { lock.unlock() }
        countingActive = active
    }

    public var isCountingActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return countingActive
    }

    /// Ingests one observation. Returns whether it was counted, and whether it
    /// established a new personal-best burst (for the pet celebration).
    @discardableResult
    public func ingest(_ observation: KeystrokeObservation) -> KeystrokeIngestResult {
        lock.lock()
        defer { lock.unlock() }

        guard countingActive, KeystrokeEventFilter.shouldCount(observation) else {
            return .ignored
        }
        if let sequence = observation.sequence {
            guard sequence > lastSequence else { return .ignored }
            lastSequence = sequence
        }

        totalKeystrokes += 1
        sessionKeystrokes += 1
        let dayKey = Self.dayKey(for: Date(timeIntervalSince1970: observation.timestamp), calendar: calendar)
        dailyKeystrokes[dayKey, default: 0] += 1

        recentTimestamps.append(observation.timestamp)
        pruneRecentTimestamps(now: observation.timestamp)

        if evaluateBurstPersonalBest(at: observation.timestamp) {
            return .countedNewPersonalBest
        }
        return .counted
    }

    public func snapshot(at now: TimeInterval) -> KeystrokeSnapshot {
        lock.lock()
        defer { lock.unlock() }

        pruneRecentTimestamps(now: now)
        pruneDailyKeystrokes(now: now)
        let today = dailyKeystrokes[Self.dayKey(for: Date(timeIntervalSince1970: now), calendar: calendar)] ?? 0
        let liveKPM: Double? = countingActive ? Double(recentTimestamps.count) : nil
        return KeystrokeSnapshot(
            totalKeystrokes: totalKeystrokes,
            keystrokesToday: today,
            sessionKeystrokes: sessionKeystrokes,
            liveKPM: liveKPM,
            bestBurstKPM: bestBurstKPM >= Self.burstMinimumKPM ? bestBurstKPM : nil,
            currentStreakDays: computeStreak(asOf: Date(timeIntervalSince1970: now)),
            countingActive: countingActive,
            hasAnyActivity: totalKeystrokes > 0
        )
    }

    /// Current all-time total (persisted + this session), for lightweight live displays.
    public var currentTotalKeystrokes: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return totalKeystrokes
    }

    /// Erases every count (total, daily, session, best burst) back to zero.
    /// Counting-active state is preserved: if counting is on, the next keystroke counts as 1.
    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        totalKeystrokes = 0
        dailyKeystrokes = [:]
        bestBurstKPM = 0
        sessionKeystrokes = 0
        recentTimestamps.removeAll(keepingCapacity: true)
        lastSequence = 0
        lastPersonalBestTriggerTime = -100
    }

    public func exportPersisted() -> PersistedKeystrokeStats {
        lock.lock()
        defer { lock.unlock() }
        return PersistedKeystrokeStats(
            totalKeystrokes: totalKeystrokes,
            dailyKeystrokes: dailyKeystrokes,
            bestBurstKPM: bestBurstKPM
        )
    }

    // MARK: - Burst personal best (direct count rate over a trailing window)

    private func evaluateBurstPersonalBest(at timestamp: TimeInterval) -> Bool {
        let windowStart = timestamp - Self.burstWindowSeconds
        // recentTimestamps is pruned to the last 60s; the burst subset is its tail.
        var burstCount = 0
        for ts in recentTimestamps.reversed() {
            if ts < windowStart { break }
            burstCount += 1
        }
        guard burstCount >= Self.burstMinimumKeystrokes else { return false }
        // Exact rate: keystrokes in the window scaled to a per-minute rate.
        // No character-to-word conversion is involved.
        let burstKPM = Double(burstCount) * (60.0 / Self.burstWindowSeconds)
        guard burstKPM >= Self.burstMinimumKPM,
              burstKPM > bestBurstKPM + Self.burstPersonalBestMarginKPM else {
            return false
        }
        bestBurstKPM = burstKPM
        guard timestamp - lastPersonalBestTriggerTime >= Self.burstPersonalBestCooldownSeconds else {
            return false
        }
        lastPersonalBestTriggerTime = timestamp
        return true
    }

    /// Drops daily aggregates far in the past so the persisted dictionary
    /// stays bounded. All-time total is unaffected. Day keys are zero-padded
    /// `YYYY-MM-DD`, so lexicographic comparison is chronological.
    /// Caller holds `lock`. 800 days is far beyond any displayable streak.
    private func pruneDailyKeystrokes(now: TimeInterval) {
        let cutoffDate = Date(timeIntervalSince1970: now).addingTimeInterval(-800 * 24 * 60 * 60)
        let cutoffKey = Self.dayKey(for: cutoffDate, calendar: calendar)
        dailyKeystrokes = dailyKeystrokes.filter { $0.key >= cutoffKey }
    }

    private func pruneRecentTimestamps(now: TimeInterval) {
        let cutoff = now - Self.kpmWindowSeconds
        if let idx = recentTimestamps.firstIndex(where: { $0 >= cutoff }) {
            if idx > 0 { recentTimestamps.removeFirst(idx) }
        } else {
            recentTimestamps.removeAll(keepingCapacity: true)
        }
    }

    private func computeStreak(asOf date: Date) -> Int {
        var streak = 0
        var cursor = calendar.startOfDay(for: date)

        let todayKey = Self.dayKey(for: cursor, calendar: calendar)
        let todayActive = (dailyKeystrokes[todayKey] ?? 0) >= Self.streakMinimumKeystrokes

        if !todayActive {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }

        while true {
            let key = Self.dayKey(for: cursor, calendar: calendar)
            if (dailyKeystrokes[key] ?? 0) >= Self.streakMinimumKeystrokes {
                streak += 1
                guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                cursor = prev
            } else {
                break
            }
        }
        return streak
    }

    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}
