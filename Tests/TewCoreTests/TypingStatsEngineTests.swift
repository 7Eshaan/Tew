import Foundation
import Testing
@testable import TewCore

@Suite("WPM Math, Time Windows, and Streaks")
struct TypingStatsEngineTests {
    @Test("Exact WPM formula with 5 chars per word and active minutes")
    func exactWPMCalculation() {
        let engine = TypingStatsEngine()
        let base: TimeInterval = 1_700_000_000.0

        // 25 insertions over 6.0s active time (0.1 min) -> (25 / 5) / 0.1 = 50.0 WPM
        for i in 0...24 {
            engine.record(category: i.isMultiple(of: 2) ? .leftHand : .rightHand, at: base + Double(i) * 0.25)
        }

        let avg = engine.averageWPM(over: .oneHour, now: base + 10.0)
        #expect(avg != nil)
        #expect(abs((avg ?? 0) - 50.0) < 0.01)
    }

    @Test("Excludes shortcuts and pauses longer than 5 seconds")
    func excludesShortcutsAndLongPauses() {
        let engine = TypingStatsEngine()
        let base: TimeInterval = 1_700_000_000.0

        // Burst 1: 25 chars over 5.0s -> 60 WPM
        // Note: 26 events spaced 0.2s apart = 5.0s active time? Wait: 25 chars = indices 0..24?
        // Let's do 25 chars spaced 0.208333s -> 24 gaps * 0.208333 = 5.0s -> (25/5)/(5/60) = 60 WPM
        for i in 0..<25 {
            engine.record(category: .leftHand, at: base + Double(i) * (5.0 / 24.0))
        }

        // Shortcut in the middle should be ignored
        engine.record(category: .shortcut, at: base + 6.0)
        engine.record(category: .shortcut, at: base + 15.0)

        // 30-second pause (> 5s excluded)
        let burst2Start = base + 35.0
        for i in 0..<25 {
            engine.record(category: .rightHand, at: burst2Start + Double(i) * (5.0 / 24.0))
        }

        // Total: 50 chars, 10.0s active -> (50/5) / (10/60) = 60.0 WPM
        let avg = engine.averageWPM(over: .oneHour, now: burst2Start + 6.0)
        #expect(avg != nil)
        #expect(abs((avg ?? 0) - 60.0) < 0.1)

        // Keystrokes today should be 50 (shortcuts excluded)
        let snap = engine.snapshot(now: burst2Start + 6.0, liveSmoothedWPM: 0)
        #expect(snap.keystrokesToday == 50)
    }

    @Test("Subtracts deletions and returns nil empty state when net chars <= 0")
    func subtractsDeletionsAndEmptyState() {
        let engine = TypingStatsEngine()
        let base: TimeInterval = 1_700_000_000.0

        // Empty state before any typing
        let empty = engine.snapshot(now: base, liveSmoothedWPM: 0)
        #expect(empty.average(for: .oneHour) == nil)
        #expect(empty.bestBurstWPM == nil)
        #expect(empty.hasAnyActivity == false)

        // 15 insertions + 5 deletions over 6.0s -> net 10 chars -> (10/5)/(6/60) = 20 WPM
        for i in 0..<15 {
            engine.record(category: .leftHand, at: base + Double(i) * 0.3)
        }
        // indices 15..19 at 0.3s steps -> total span from 0 to 19*0.3 = 5.7s; add final delete at 6.0s
        for i in 15..<19 {
            engine.record(category: .delete, at: base + Double(i) * 0.3)
        }
        engine.record(category: .delete, at: base + 6.0)

        let avg = engine.averageWPM(over: .oneHour, now: base + 6.5)
        #expect(avg != nil)
        #expect(abs((avg ?? 0) - 20.0) < 0.05)

        // Pure deletions -> net chars = 0 -> nil empty state (never negative)
        let deleteOnly = TypingStatsEngine()
        for i in 0..<5 {
            deleteOnly.record(category: .delete, at: base + Double(i) * 0.5)
        }
        #expect(deleteOnly.averageWPM(over: .oneHour, now: base + 3.0) == nil)
    }

    @Test("Time window isolation across 1h, 6h, 12h, and 24h")
    func slidingTimeWindows() {
        let engine = TypingStatsEngine()
        let now: TimeInterval = 1_700_100_000.0

        func recordBurst(at start: TimeInterval, chars: Int, seconds: Double) {
            for i in 0..<chars {
                let ts = start + (Double(i) / Double(max(1, chars - 1))) * seconds
                engine.record(category: .leftHand, at: ts)
            }
        }

        // 26h ago -> outside all windows
        recordBurst(at: now - 26 * 3600, chars: 30, seconds: 6.0)
        // 16h ago -> only in 24h (50 chars / 10s = 60 WPM)
        recordBurst(at: now - 16 * 3600, chars: 50, seconds: 10.0)
        // 8h ago -> in 12h & 24h (30 chars / 10s = 36 WPM)
        recordBurst(at: now - 8 * 3600, chars: 30, seconds: 10.0)
        // 3h ago -> in 6h, 12h, 24h (40 chars / 10s = 48 WPM)
        recordBurst(at: now - 3 * 3600, chars: 40, seconds: 10.0)
        // 15m ago -> in 1h, 6h, 12h, 24h (25 chars / 10s = 30 WPM)
        recordBurst(at: now - 15 * 60, chars: 25, seconds: 10.0)

        let snap = engine.snapshot(now: now, liveSmoothedWPM: 0, selectedSparklineWindow: .twentyFourHours)

        #expect(abs((snap.average(for: .oneHour) ?? 0) - 30.0) < 0.2)
        // 6h = (40 + 25) chars / 20s = 65/5 / (20/60) = 39.0 WPM
        #expect(abs((snap.average(for: .sixHours) ?? 0) - 39.0) < 0.2)
        // 12h = (30 + 40 + 25) chars / 30s = 95/5 / 0.5 = 38.0 WPM
        #expect(abs((snap.average(for: .twelveHours) ?? 0) - 38.0) < 0.2)
        // 24h = (50 + 30 + 40 + 25) chars / 40s = 145/5 / (40/60) = 43.5 WPM
        #expect(abs((snap.average(for: .twentyFourHours) ?? 0) - 43.5) < 0.2)
        #expect(snap.sparkline.count == 24)
        #expect(snap.sparkline.contains(where: { $0 > 0 }))
    }

    @Test("Day streak counts consecutive active days and survives today before first keystroke")
    func dayStreakCalculation() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        let day3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
        let day2 = cal.date(byAdding: .day, value: -1, to: day3)!
        let day1 = cal.date(byAdding: .day, value: -2, to: day3)!
        let gapDay = cal.date(byAdding: .day, value: -4, to: day3)!

        let persisted = PersistedTypingStats(
            buckets: [],
            dailyKeystrokes: [
                TypingStatsEngine.dayKey(for: gapDay, calendar: cal): 200,
                TypingStatsEngine.dayKey(for: day1, calendar: cal): 80,
                TypingStatsEngine.dayKey(for: day2, calendar: cal): 120
            ],
            bestBurstWPM: 72.0
        )

        let engine = TypingStatsEngine(persisted: persisted, calendar: cal)

        // Before typing today, streak from yesterday+day1 is 2
        let morning = engine.snapshot(now: day3.timeIntervalSince1970, liveSmoothedWPM: 0)
        #expect(morning.currentStreakDays == 2)

        // After hitting minimum keystrokes today, streak becomes 3
        for i in 0..<TypingStatsEngine.streakMinimumKeystrokes {
            engine.record(category: .leftHand, at: day3.timeIntervalSince1970 + Double(i) * 0.2)
        }
        let active = engine.snapshot(now: day3.timeIntervalSince1970 + 10.0, liveSmoothedWPM: 0)
        #expect(active.currentStreakDays == 3)
        #expect(active.bestBurstWPM == 72.0)
    }

    @Test("Stats and preferences JSON round-trip cleanly")
    func persistenceRoundTrip() throws {
        let engine = TypingStatsEngine()
        let base: TimeInterval = 1_700_000_000.0
        for i in 0..<20 {
            engine.record(category: .leftHand, at: base + Double(i) * 0.15)
        }
        let exported = engine.exportPersisted()
        let data = try JSONEncoder().encode(exported)
        let decoded = try JSONDecoder().decode(PersistedTypingStats.self, from: data)
        #expect(decoded == exported)

        let prefs = TewPreferences(petName: "Sprout", showWPMInMenuBar: true, typingSoundsEnabled: false, agentTrackingEnabled: true, sleepTimeoutSeconds: 90)
        let pData = try JSONEncoder().encode(prefs)
        let pDecoded = try JSONDecoder().decode(TewPreferences.self, from: pData)
        #expect(pDecoded == prefs)
    }
}
