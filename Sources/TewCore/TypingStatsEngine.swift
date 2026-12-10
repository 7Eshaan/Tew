import Foundation

public enum TimeWindow: String, CaseIterable, Codable, Sendable, Identifiable {
    case oneHour = "1h"
    case sixHours = "6h"
    case twelveHours = "12h"
    case twentyFourHours = "24h"

    public var id: String { rawValue }

    public var durationSeconds: TimeInterval {
        switch self {
        case .oneHour: 3600
        case .sixHours: 6 * 3600
        case .twelveHours: 12 * 3600
        case .twentyFourHours: 24 * 3600
        }
    }

    public var sparklineSlotCount: Int {
        switch self {
        case .oneHour: 12       // 5-min slots
        case .sixHours: 18      // 20-min slots
        case .twelveHours: 24   // 30-min slots
        case .twentyFourHours: 24 // 1-hour slots
        }
    }
}

public struct MinuteStatBucket: Codable, Sendable, Equatable {
    public let minuteEpoch: Int64
    public var insertions: Int
    public var deletions: Int
    public var activeSeconds: Double
    public var totalKeystrokes: Int

    public init(
        minuteEpoch: Int64,
        insertions: Int = 0,
        deletions: Int = 0,
        activeSeconds: Double = 0,
        totalKeystrokes: Int = 0
    ) {
        self.minuteEpoch = minuteEpoch
        self.insertions = insertions
        self.deletions = deletions
        self.activeSeconds = activeSeconds
        self.totalKeystrokes = totalKeystrokes
    }
}

public struct TypingStatsSnapshot: Sendable, Equatable {
    public let liveWPM: Double?
    public let averages: [TimeWindow: Double?]
    public let sparkline: [Double]
    public let keystrokesToday: Int
    public let bestBurstWPM: Double?
    public let currentStreakDays: Int
    public let hasAnyActivity: Bool

    public func average(for window: TimeWindow) -> Double? {
        averages[window] ?? nil
    }
}

public struct PersistedTypingStats: Codable, Sendable, Equatable {
    public var buckets: [MinuteStatBucket]
    public var dailyKeystrokes: [String: Int] // "YYYY-MM-DD" -> count
    public var bestBurstWPM: Double

    public init(
        buckets: [MinuteStatBucket] = [],
        dailyKeystrokes: [String: Int] = [:],
        bestBurstWPM: Double = 0.0
    ) {
        self.buckets = buckets
        self.dailyKeystrokes = dailyKeystrokes
        self.bestBurstWPM = bestBurstWPM
    }
}

/// Computes WPM, sliding time-window averages (1h/6h/12h/24h), sparklines,
/// today's keystrokes, best burst, and day streaks using wall-clock Date timestamps.
///
/// Formula:
///   WPM = (netCharacters / 5.0) / (activeSeconds / 60.0)
///   - Excludes `.shortcut` events completely
///   - Excludes inter-key pauses > 5.0 seconds
///   - Subtracts `.delete` events from insertions (clamped >= 0)
public final class TypingStatsEngine: @unchecked Sendable {
    public static let maxActiveGapSeconds: TimeInterval = 5.0
    public static let streakMinimumKeystrokes: Int = 25

    private var bucketsByMinute: [Int64: MinuteStatBucket] = [:]
    private var dailyKeystrokes: [String: Int] = [:]
    private var bestBurstWPM: Double = 0.0

    private var lastTypingTimestamp: TimeInterval?
    private var recentBurstEvents: [ReducedKeyEvent] = []
    private var calendar: Calendar

    public init(
        persisted: PersistedTypingStats = PersistedTypingStats(),
        calendar: Calendar = .current
    ) {
        self.calendar = calendar
        for b in persisted.buckets {
            bucketsByMinute[b.minuteEpoch] = b
        }
        self.dailyKeystrokes = persisted.dailyKeystrokes
        self.bestBurstWPM = persisted.bestBurstWPM
    }

    /// Records an input event using wall-clock `wallTime` (seconds since 1970).
    /// Returns `true` if `bestBurstWPM` increased.
    @discardableResult
    public func record(category: KeyCategory, at wallTime: TimeInterval) -> Bool {
        guard category != .shortcut else {
            return false
        }

        let minuteEpoch = Int64(floor(wallTime / 60.0))
        var bucket = bucketsByMinute[minuteEpoch] ?? MinuteStatBucket(minuteEpoch: minuteEpoch)

        var activeDelta: Double = 0.0
        if let prev = lastTypingTimestamp {
            let gap = wallTime - prev
            if gap > 0 && gap <= Self.maxActiveGapSeconds {
                activeDelta = gap
            }
        }
        lastTypingTimestamp = wallTime

        switch category {
        case .leftHand, .rightHand:
            bucket.insertions += 1
        case .delete:
            bucket.deletions += 1
        case .shortcut:
            break
        }
        bucket.activeSeconds += activeDelta
        bucket.totalKeystrokes += 1
        bucketsByMinute[minuteEpoch] = bucket

        let dayKey = Self.dayKey(for: Date(timeIntervalSince1970: wallTime), calendar: calendar)
        dailyKeystrokes[dayKey, default: 0] += 1

        // Track 5-second burst WPM using the same strict WPM formula
        recentBurstEvents.append(ReducedKeyEvent(timestamp: wallTime, category: category))
        let burstCutoff = wallTime - 5.0
        if let firstValid = recentBurstEvents.firstIndex(where: { $0.timestamp >= burstCutoff }) {
            if firstValid > 0 { recentBurstEvents.removeFirst(firstValid) }
        } else {
            recentBurstEvents.removeAll(keepingCapacity: true)
        }

        let updatedBest = evaluateBurstPersonalBest()
        pruneOldBuckets(now: wallTime)
        return updatedBest
    }

    /// Computes a full stats snapshot as of `now` (wall-clock seconds since 1970).
    public func snapshot(now: TimeInterval, liveSmoothedWPM: Double, selectedSparklineWindow: TimeWindow = .oneHour) -> TypingStatsSnapshot {
        pruneOldBuckets(now: now)

        var averages: [TimeWindow: Double?] = [:]
        for window in TimeWindow.allCases {
            averages[window] = averageWPM(over: window, now: now)
        }

        let todayKey = Self.dayKey(for: Date(timeIntervalSince1970: now), calendar: calendar)
        let todayCount = dailyKeystrokes[todayKey] ?? 0
        let streak = computeStreak(asOf: Date(timeIntervalSince1970: now))
        let spark = buildSparkline(window: selectedSparklineWindow, now: now)

        let hasAny = todayCount > 0 || bestBurstWPM > 0 || averages.values.contains(where: { $0 != nil })
        let live: Double? = liveSmoothedWPM >= 1.0 ? liveSmoothedWPM : nil

        return TypingStatsSnapshot(
            liveWPM: live,
            averages: averages,
            sparkline: spark,
            keystrokesToday: todayCount,
            bestBurstWPM: bestBurstWPM >= 10.0 ? bestBurstWPM : nil,
            currentStreakDays: streak,
            hasAnyActivity: hasAny
        )
    }

    public func averageWPM(over window: TimeWindow, now: TimeInterval) -> Double? {
        let cutoffMinute = Int64(floor((now - window.durationSeconds) / 60.0))
        let currentMinute = Int64(floor(now / 60.0))

        var insertions = 0
        var deletions = 0
        var activeSeconds = 0.0

        for (minute, bucket) in bucketsByMinute where minute >= cutoffMinute && minute <= currentMinute {
            insertions += bucket.insertions
            deletions += bucket.deletions
            activeSeconds += bucket.activeSeconds
        }

        return Self.calculateWPM(insertions: insertions, deletions: deletions, activeSeconds: activeSeconds)
    }

    public func exportPersisted() -> PersistedTypingStats {
        PersistedTypingStats(
            buckets: bucketsByMinute.values.sorted { $0.minuteEpoch < $1.minuteEpoch },
            dailyKeystrokes: dailyKeystrokes,
            bestBurstWPM: bestBurstWPM
        )
    }

    public static func calculateWPM(insertions: Int, deletions: Int, activeSeconds: Double) -> Double? {
        let netChars = max(0, insertions - deletions)
        guard netChars > 0, activeSeconds >= 1.0 else {
            return nil
        }
        let words = Double(netChars) / 5.0
        let minutes = activeSeconds / 60.0
        return words / minutes
    }

    private func evaluateBurstPersonalBest() -> Bool {
        guard recentBurstEvents.count >= 15,
              let first = recentBurstEvents.first,
              let last = recentBurstEvents.last else {
            return false
        }
        var ins = 0
        var del = 0
        var active = 0.0
        var prevTs: TimeInterval?

        for ev in recentBurstEvents {
            if let p = prevTs {
                let d = ev.timestamp - p
                if d > 0 && d <= Self.maxActiveGapSeconds {
                    active += d
                }
            }
            prevTs = ev.timestamp
            if ev.category == .delete { del += 1 }
            else if ev.category != .shortcut { ins += 1 }
        }

        guard last.timestamp - first.timestamp >= 2.0,
              let wpm = Self.calculateWPM(insertions: ins, deletions: del, activeSeconds: active),
              wpm >= 15.0 else {
            return false
        }
        if wpm > bestBurstWPM {
            bestBurstWPM = wpm
            return true
        }
        return false
    }

    private func buildSparkline(window: TimeWindow, now: TimeInterval) -> [Double] {
        let slots = window.sparklineSlotCount
        let slotDuration = window.durationSeconds / Double(slots)
        let start = now - window.durationSeconds

        var slotInsertions = Array(repeating: 0, count: slots)
        var slotDeletions = Array(repeating: 0, count: slots)
        var slotActive = Array(repeating: 0.0, count: slots)

        for (minute, bucket) in bucketsByMinute {
            let bucketTime = Double(minute) * 60.0 + 30.0
            guard bucketTime >= start && bucketTime <= now + 60.0 else { continue }
            let rawIdx = Int(floor((bucketTime - start) / slotDuration))
            let idx = min(slots - 1, max(0, rawIdx))
            slotInsertions[idx] += bucket.insertions
            slotDeletions[idx] += bucket.deletions
            slotActive[idx] += bucket.activeSeconds
        }

        return (0..<slots).map { idx in
            Self.calculateWPM(
                insertions: slotInsertions[idx],
                deletions: slotDeletions[idx],
                activeSeconds: slotActive[idx]
            ) ?? 0.0
        }
    }

    private func computeStreak(asOf date: Date) -> Int {
        var streak = 0
        var cursor = calendar.startOfDay(for: date)

        let todayKey = Self.dayKey(for: cursor, calendar: calendar)
        let todayActive = (dailyKeystrokes[todayKey] ?? 0) >= Self.streakMinimumKeystrokes

        if !todayActive {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else {
                return 0
            }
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

    private func pruneOldBuckets(now: TimeInterval) {
        // Keep 25 hours of minute buckets to cover 24h window cleanly
        let keepCutoff = Int64(floor((now - 25 * 3600) / 60.0))
        bucketsByMinute = bucketsByMinute.filter { $0.key >= keepCutoff }
    }

    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
}
