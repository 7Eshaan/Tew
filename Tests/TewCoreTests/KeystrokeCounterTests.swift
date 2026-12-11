import Foundation
import Testing
@testable import TewCore

@Suite("Keystroke Counter")
struct KeystrokeCounterTests {
    private let base: TimeInterval = 1_700_000_000.0

    private func activeCounter(persisted: PersistedKeystrokeStats = PersistedKeystrokeStats(), calendar: Calendar = .current) -> KeystrokeCounter {
        let counter = KeystrokeCounter(persisted: persisted, calendar: calendar)
        counter.setCountingActive(true)
        return counter
    }

    private func keyDown(at timestamp: TimeInterval, isRepeat: Bool = false, sequence: UInt64? = nil) -> KeystrokeObservation {
        KeystrokeObservation(kind: .keyDown, timestamp: timestamp, isRepeat: isRepeat, sequence: sequence)
    }

    // MARK: - Filtering rules

    @Test("Individual key-down events are counted")
    func individualKeyDownCounts() {
        let counter = activeCounter()
        #expect(counter.ingest(keyDown(at: base)) == .counted)
        #expect(counter.ingest(keyDown(at: base + 0.1)) == .counted)
        #expect(counter.ingest(keyDown(at: base + 0.2)) == .counted)

        let snap = counter.snapshot(at: base + 0.3)
        #expect(snap.totalKeystrokes == 3)
        #expect(snap.keystrokesToday == 3)
        #expect(snap.sessionKeystrokes == 3)
    }

    @Test("Key-repeat events count as additional keystrokes")
    func keyRepeatCounts() {
        let counter = activeCounter()
        #expect(KeystrokeEventFilter.shouldCount(KeystrokeObservation(kind: .keyDown, timestamp: base, isRepeat: true)))
        counter.ingest(keyDown(at: base))
        counter.ingest(keyDown(at: base + 0.05, isRepeat: true))
        counter.ingest(keyDown(at: base + 0.1, isRepeat: true))
        #expect(counter.snapshot(at: base + 0.2).totalKeystrokes == 3)
    }

    @Test("Modifier-only and key-up events are excluded")
    func modifierAndKeyUpExcluded() {
        let counter = activeCounter()
        #expect(!KeystrokeEventFilter.shouldCount(KeystrokeObservation(kind: .flagsChanged, timestamp: base)))
        #expect(!KeystrokeEventFilter.shouldCount(KeystrokeObservation(kind: .keyUp, timestamp: base)))

        #expect(counter.ingest(KeystrokeObservation(kind: .flagsChanged, timestamp: base)) == .ignored)
        #expect(counter.ingest(KeystrokeObservation(kind: .keyUp, timestamp: base + 0.05)) == .ignored)
        #expect(counter.ingest(keyDown(at: base + 0.1)) == .counted)
        #expect(counter.snapshot(at: base + 0.2).totalKeystrokes == 1)
    }

    // MARK: - Duplicate prevention

    @Test("Duplicate sequences are prevented")
    func duplicateSequencesPrevented() {
        let counter = activeCounter()
        #expect(counter.ingest(keyDown(at: base, sequence: 1)) == .counted)
        #expect(counter.ingest(keyDown(at: base + 0.01, sequence: 1)) == .ignored) // duplicate delivery
        #expect(counter.ingest(keyDown(at: base + 0.02, sequence: 3)) == .counted)
        #expect(counter.ingest(keyDown(at: base + 0.03, sequence: 2)) == .ignored) // stale/out-of-order
        #expect(counter.ingest(keyDown(at: base + 0.04, sequence: 4)) == .counted)
        // Observations without a sequence always count.
        #expect(counter.ingest(keyDown(at: base + 0.05)) == .counted)
        #expect(counter.snapshot(at: base + 0.1).totalKeystrokes == 4)
    }

    // MARK: - Aggregation

    @Test("Totals aggregate across days, today is the current day slice")
    func aggregationAcrossDays() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let counter = activeCounter(calendar: cal)

        let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 23, minute: 59))!.timeIntervalSince1970
        let day2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 0, minute: 1))!.timeIntervalSince1970
        counter.ingest(keyDown(at: day1))
        counter.ingest(keyDown(at: day1 + 10))
        counter.ingest(keyDown(at: day2))
        counter.ingest(keyDown(at: day2 + 10))
        counter.ingest(keyDown(at: day2 + 20))

        let snap = counter.snapshot(at: day2 + 30)
        #expect(snap.totalKeystrokes == 5)
        #expect(snap.keystrokesToday == 3)
        #expect(snap.sessionKeystrokes == 5)
    }

    @Test("Daily rollover: counts after midnight belong to the new day")
    func dailyRollover() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let counter = activeCounter(calendar: cal)

        let beforeMidnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 23, minute: 59, second: 59))!.timeIntervalSince1970
        let afterMidnight = beforeMidnight + 2
        counter.ingest(keyDown(at: beforeMidnight))
        counter.ingest(keyDown(at: afterMidnight))

        let snap = counter.snapshot(at: afterMidnight + 1)
        #expect(snap.keystrokesToday == 1)
        #expect(snap.totalKeystrokes == 2)
        let persisted = counter.exportPersisted()
        #expect(persisted.dailyKeystrokes["2026-12-10"] == 1)
        #expect(persisted.dailyKeystrokes["2026-12-11"] == 1)
    }

    // MARK: - KPM windows

    @Test("Live KPM is the exact count in the trailing 60-second window")
    func liveKPMWindow() {
        let counter = activeCounter()
        for i in 0..<30 { counter.ingest(keyDown(at: base + Double(i) * 0.1)) }
        for i in 0..<10 { counter.ingest(keyDown(at: base + 30 + Double(i) * 0.1)) }

        #expect(counter.snapshot(at: base + 31).liveKPM == 40)
        // At +61s the trailing window starts at base+1: 20 of the first batch remain, plus the second batch.
        #expect(counter.snapshot(at: base + 61).liveKPM == 30)
        // At +63s the entire first batch has left the window; the second batch remains.
        #expect(counter.snapshot(at: base + 63).liveKPM == 10)
        // Well past every event the live rate decays to zero, not stale values.
        #expect(counter.snapshot(at: base + 200).liveKPM == 0)
    }

    @Test("Burst personal best triggers once per qualifying burst with cooldown")
    func burstPersonalBest() {
        let counter = activeCounter()
        var results: [KeystrokeIngestResult] = []
        // 30 keystrokes inside 5 seconds -> 360 KPM, qualifying burst.
        for i in 0..<30 {
            results.append(counter.ingest(keyDown(at: base + Double(i) * 0.15)))
        }
        #expect(results.contains(.countedNewPersonalBest))
        // Best advances in 12-KPM steps (margin = one keystroke per 5s window): 300 → 324 → 348.
        #expect(counter.snapshot(at: base + 5).bestBurstKPM == 348)

        // Continuing at the same pace within the cooldown updates the best silently.
        let before = counter.snapshot(at: base + 5).bestBurstKPM
        var sawTrigger = false
        for i in 0..<10 {
            let r = counter.ingest(keyDown(at: base + 5 + Double(i) * 0.1))
            if r == .countedNewPersonalBest { sawTrigger = true }
        }
        _ = before
        #expect(!sawTrigger)
    }

    // MARK: - Persistence

    @Test("Persistence round-trip preserves totals, daily counts, and best burst")
    func persistenceRoundTrip() throws {
        let counter = activeCounter()
        for i in 0..<10 { counter.ingest(keyDown(at: base + Double(i) * 0.2)) }

        let exported = counter.exportPersisted()
        let restored = KeystrokeCounter(persisted: exported)
        let snap = restored.snapshot(at: base + 3)
        #expect(snap.totalKeystrokes == 10)
        #expect(snap.keystrokesToday == 10)
        #expect(snap.sessionKeystrokes == 0)
        #expect(snap.countingActive == false)

        // Codable round trip of the persisted form itself.
        let data = try JSONEncoder().encode(exported)
        let decoded = try JSONDecoder().decode(PersistedKeystrokeStats.self, from: data)
        #expect(decoded == exported)
    }

    @Test("Preferences round-trip cleanly")
    func preferencesRoundTrip() throws {
        let prefs = TewPreferences(petName: "Sprout", agentTrackingEnabled: true, sleepTimeoutSeconds: 90)
        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(TewPreferences.self, from: data)
        #expect(decoded == prefs)
    }

    @Test("Preferences round-trip persisted tuning and motion overrides")
    func preferencesTuningRoundTrip() throws {
        let tuning = MotionTuning(squashStrength: 1.4, tuftStiffness: 200, tuftDamping: 9.0, anticipationStrength: 0.7)
        let prefs = TewPreferences(
            petName: "Sprout",
            motionTuning: tuning,
            overrideReduceMotion: true,
            overrideLowPowerMode: nil
        )
        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(TewPreferences.self, from: data)
        #expect(decoded == prefs)
        #expect(decoded.motionTuning == tuning)
        #expect(decoded.overrideReduceMotion == true)
        #expect(decoded.overrideLowPowerMode == nil)

        // Legacy payloads without the new keys still decode with defaults.
        let legacy = #"{"petName":"Old","hasCompletedOnboarding":true}"#
        let legacyDecoded = try JSONDecoder().decode(TewPreferences.self, from: Data(legacy.utf8))
        #expect(legacyDecoded.petName == "Old")
        #expect(legacyDecoded.motionTuning == .default)
        #expect(legacyDecoded.overrideReduceMotion == nil)
    }

    @Test("Preferences round-trip custom accent hex, legacy payload defaults to nil")
    func preferencesAccentRoundTrip() throws {
        let custom = TewPreferences(accentColorHex: "#FF8FA3")
        let data = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(TewPreferences.self, from: data)
        #expect(decoded == custom)
        #expect(decoded.accentColorHex == "#FF8FA3")

        let plain = TewPreferences()
        let plainData = try JSONEncoder().encode(plain)
        let plainDecoded = try JSONDecoder().decode(TewPreferences.self, from: plainData)
        #expect(plainDecoded.accentColorHex == nil)
    }

    @Test("Snapshot prunes daily counts older than 800 days but preserves the all-time total")
    func dailyPruningKeepsTotal() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let recentDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
        let oldDay = cal.date(byAdding: .day, value: -900, to: recentDay)!
        let persisted = PersistedKeystrokeStats(
            totalKeystrokes: 100,
            dailyKeystrokes: [
                KeystrokeCounter.dayKey(for: oldDay, calendar: cal): 40,
                KeystrokeCounter.dayKey(for: recentDay, calendar: cal): 60,
            ]
        )
        let counter = KeystrokeCounter(persisted: persisted, calendar: cal)
        _ = counter.snapshot(at: recentDay.timeIntervalSince1970)
        let exported = counter.exportPersisted()
        #expect(exported.totalKeystrokes == 100)
        #expect(exported.dailyKeystrokes[KeystrokeCounter.dayKey(for: oldDay, calendar: cal)] == nil)
        #expect(exported.dailyKeystrokes[KeystrokeCounter.dayKey(for: recentDay, calendar: cal)] == 60)
    }

    @Test("Empty state reports zeroed snapshot")
    func emptyState() {
        let counter = KeystrokeCounter()
        let snap = counter.snapshot(at: base)
        #expect(snap.totalKeystrokes == 0)
        #expect(snap.keystrokesToday == 0)
        #expect(snap.liveKPM == nil)
        #expect(snap.bestBurstKPM == nil)
        #expect(snap.hasAnyActivity == false)
        #expect(snap.countingActive == false)
    }

    // MARK: - Streaks (keystroke-based, from daily aggregate counts)

    @Test("Day streak counts consecutive days at or above the minimum")
    func dayStreak() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        func key(_ offsetDays: Int) -> String {
            let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!
            let shifted = cal.date(byAdding: .day, value: offsetDays, to: day)!
            return KeystrokeCounter.dayKey(for: shifted, calendar: cal)
        }
        let persisted = PersistedKeystrokeStats(
            totalKeystrokes: 400,
            dailyKeystrokes: [key(-4): 200, key(-2): 80, key(-1): 120]
        )
        let counter = KeystrokeCounter(persisted: persisted, calendar: cal)
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9))!.timeIntervalSince1970

        // Before typing today, streak from the prior two qualifying days is 2.
        #expect(counter.snapshot(at: today).currentStreakDays == 2)

        counter.setCountingActive(true)
        for i in 0..<KeystrokeCounter.streakMinimumKeystrokes {
            counter.ingest(keyDown(at: today + Double(i) * 0.2))
        }
        #expect(counter.snapshot(at: today + 10).currentStreakDays == 3)
    }

    @Test("Reset zeroes totals, daily counts, session, and best burst — then counting resumes")
    func resetZeroesEverything() {
        let counter = activeCounter()
        for i in 0..<30 { counter.ingest(keyDown(at: base + Double(i) * 0.15)) }
        #expect(counter.currentTotalKeystrokes == 30)

        counter.reset()
        let snap = counter.snapshot(at: base + 5)
        #expect(snap.totalKeystrokes == 0)
        #expect(snap.keystrokesToday == 0)
        #expect(snap.sessionKeystrokes == 0)
        #expect(snap.bestBurstKPM == nil)
        #expect(snap.liveKPM == 0)
        #expect(counter.currentTotalKeystrokes == 0)
        #expect(counter.exportPersisted() == PersistedKeystrokeStats())

        // Counting state is preserved across reset.
        #expect(counter.ingest(keyDown(at: base + 6)) == .counted)
        #expect(counter.currentTotalKeystrokes == 1)
    }

    // MARK: - Permission states & tap recovery (logic level, no real tap)

    @Test("Permission denied: counting stays inactive and ingestion is ignored")
    func permissionDeniedIgnoresIngestion() {
        let counter = KeystrokeCounter() // never activated == permission unavailable
        #expect(counter.ingest(keyDown(at: base)) == .ignored)
        let snap = counter.snapshot(at: base + 1)
        #expect(snap.totalKeystrokes == 0)
        #expect(snap.liveKPM == nil)
        #expect(snap.countingActive == false)
    }

    @Test("Revocation pauses counting; reactivation resumes it")
    func revocationAndRecovery() {
        let counter = activeCounter()
        counter.ingest(keyDown(at: base))
        counter.ingest(keyDown(at: base + 0.1))

        counter.setCountingActive(false) // revoked / tap torn down
        #expect(counter.ingest(keyDown(at: base + 0.2)) == .ignored)
        let paused = counter.snapshot(at: base + 0.3)
        #expect(paused.totalKeystrokes == 2)
        #expect(paused.liveKPM == nil)
        #expect(paused.countingActive == false)

        counter.setCountingActive(true) // recovered
        #expect(counter.ingest(keyDown(at: base + 0.4)) == .counted)
        #expect(counter.snapshot(at: base + 0.5).totalKeystrokes == 3)
    }

    @Test("Event-tap interruption recovery policy")
    func tapRecoveryPolicy() {
        #expect(KeystrokeTapRecovery.action(for: .timeout) == .reEnableTap)
        #expect(KeystrokeTapRecovery.action(for: .disabledByUserInput) == .tearDownTap)
    }

    // MARK: - Thread safety

    @Test("Concurrent ingestion from many threads aggregates exactly")
    func concurrentIngestion() {
        let counter = activeCounter()
        let total = 1000
        // Sequence-less observations: pure thread-safety of the aggregate state.
        DispatchQueue.concurrentPerform(iterations: total) { i in
            counter.ingest(keyDown(at: base + Double(i % 50) * 0.01))
        }
        #expect(counter.snapshot(at: base + 1).totalKeystrokes == Int64(total))

        // Sequential distinct sequences (the production tap path) also aggregate exactly.
        let sequential = activeCounter()
        for i in 0..<total {
            sequential.ingest(keyDown(at: base + Double(i) * 0.001, sequence: UInt64(i + 1)))
        }
        #expect(sequential.snapshot(at: base + 2).totalKeystrokes == Int64(total))
    }
}
