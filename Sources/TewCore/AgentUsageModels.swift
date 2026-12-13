import Foundation

public enum UsageDataSource: String, Codable, Sendable, Equatable {
    case statusLine
    case sessionLog
    case cliCommand
    case preview

    public var displayName: String {
        switch self {
        case .statusLine: "statusLine"
        case .sessionLog: "Local session log"
        case .cliCommand: "CLI snapshot"
        case .preview: "Preview"
        }
    }
}

public struct UsageWindowSnapshot: Codable, Sendable, Equatable {
    /// Consumed share of the window (0...100).
    public let usedPercent: Double
    /// Unix timestamp (seconds since 1970) when this window resets, if known.
    public let resetsAt: TimeInterval?
    /// Window length in minutes (e.g. 300 = 5h, 10080 = 7d).
    public let windowMinutes: Int

    public init(usedPercent: Double, resetsAt: TimeInterval? = nil, windowMinutes: Int) {
        self.usedPercent = min(100.0, max(0.0, usedPercent))
        self.resetsAt = resetsAt
        self.windowMinutes = windowMinutes
    }

    /// Returns 0 once `resetsAt` has elapsed so stale bars reset automatically on time.
    public func effectiveUsedPercent(at now: TimeInterval) -> Double {
        if let resetsAt, now >= resetsAt {
            return 0.0
        }
        return usedPercent
    }

    public func isExpired(at now: TimeInterval) -> Bool {
        guard let resetsAt else { return false }
        return now >= resetsAt
    }

    /// Human-friendly reset countdown (e.g. "2h 14m", "3d 5h", or "Reset").
    public func formattedResetCountdown(at now: TimeInterval) -> String? {
        guard let resetsAt else { return nil }
        let remaining = resetsAt - now
        if remaining <= 0 { return "Reset" }
        let totalMinutes = Int(ceil(remaining / 60.0))
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let mins = totalMinutes % 60
        if days > 0 {
            return "\(days)d \(hours)h"
        }
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(max(1, mins))m"
    }
}

public struct AgentUsageSnapshot: Codable, Sendable, Equatable, Identifiable {
    public var id: String { provider.rawValue }
    public let provider: AgentProvider
    public let fiveHour: UsageWindowSnapshot?
    public let weekly: UsageWindowSnapshot?
    public let updatedAt: TimeInterval
    public let source: UsageDataSource

    public init(
        provider: AgentProvider,
        fiveHour: UsageWindowSnapshot?,
        weekly: UsageWindowSnapshot?,
        updatedAt: TimeInterval,
        source: UsageDataSource
    ) {
        self.provider = provider
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.updatedAt = updatedAt
        self.source = source
    }

    /// Primary percentage for the collapsed ring (prefers 5h window, falls back to weekly).
    public func primaryPercent(at now: TimeInterval) -> Double {
        if let five = fiveHour {
            return five.effectiveUsedPercent(at: now)
        }
        if let week = weekly {
            return week.effectiveUsedPercent(at: now)
        }
        return 0.0
    }
}

/// Compact datagram sent by `TewHook --statusline` over `agent.sock`.
/// Contains ONLY numeric quota percentages & reset timestamps — never prompts or code.
public struct AgentUsagePacket: Codable, Sendable, Equatable {
    public let kind: String
    public let provider: AgentProvider
    public let fiveHourUsedPercent: Double?
    public let fiveHourResetsAt: TimeInterval?
    public let weeklyUsedPercent: Double?
    public let weeklyResetsAt: TimeInterval?
    public let timestamp: TimeInterval
    public let source: UsageDataSource

    public init(
        provider: AgentProvider,
        fiveHourUsedPercent: Double?,
        fiveHourResetsAt: TimeInterval?,
        weeklyUsedPercent: Double?,
        weeklyResetsAt: TimeInterval?,
        timestamp: TimeInterval,
        source: UsageDataSource = .statusLine
    ) {
        self.kind = "usage"
        self.provider = provider
        self.fiveHourUsedPercent = fiveHourUsedPercent
        self.fiveHourResetsAt = fiveHourResetsAt
        self.weeklyUsedPercent = weeklyUsedPercent
        self.weeklyResetsAt = weeklyResetsAt
        self.timestamp = timestamp
        self.source = source
    }

    public func toSnapshot() -> AgentUsageSnapshot? {
        guard fiveHourUsedPercent != nil || weeklyUsedPercent != nil else { return nil }
        let five = fiveHourUsedPercent.map {
            UsageWindowSnapshot(usedPercent: $0, resetsAt: fiveHourResetsAt, windowMinutes: 300)
        }
        let week = weeklyUsedPercent.map {
            UsageWindowSnapshot(usedPercent: $0, resetsAt: weeklyResetsAt, windowMinutes: 10080)
        }
        return AgentUsageSnapshot(
            provider: provider,
            fiveHour: five,
            weekly: week,
            updatedAt: timestamp,
            source: source
        )
    }
}

/// Thread-safe store holding the latest usage-limit snapshot per AI provider.
public final class AgentUsageStore: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshotsByProvider: [AgentProvider: AgentUsageSnapshot] = [:]

    public init(persisted: [AgentUsageSnapshot] = []) {
        for snap in persisted where snap.source != .preview {
            snapshotsByProvider[snap.provider] = snap
        }
    }

    public func update(_ snapshot: AgentUsageSnapshot) {
        lock.lock()
        defer { lock.unlock() }
        // Don't let an older timestamp overwrite a newer real reading
        if let existing = snapshotsByProvider[snapshot.provider],
           existing.source != .preview,
           snapshot.source != .preview,
           snapshot.updatedAt < existing.updatedAt {
            return
        }
        snapshotsByProvider[snapshot.provider] = snapshot
    }

    public func remove(provider: AgentProvider) {
        lock.lock()
        defer { lock.unlock() }
        snapshotsByProvider.removeValue(forKey: provider)
    }

    public func clearPreviewSnapshots() {
        lock.lock()
        defer { lock.unlock() }
        snapshotsByProvider = snapshotsByProvider.filter { $0.value.source != .preview }
    }

    public func snapshots(orderedBy providers: [AgentProvider] = AgentProvider.allCases) -> [AgentUsageSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return providers.compactMap { snapshotsByProvider[$0] }
    }

    public func exportPersisted() -> [AgentUsageSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return AgentProvider.allCases
            .compactMap { snapshotsByProvider[$0] }
            .filter { $0.source != .preview }
    }
}

/// Pure parsers for local provider quota telemetry (zero network, zero auth tokens).
public enum AgentUsageParser {
    /// Parses Claude Code or Antigravity `statusLine` / `agy usage --json` payloads.
    /// Extracts ONLY numeric `rate_limits` fields and ignores all conversation/workspace text.
    public static func parseStatusLineJSON(
        _ data: Data,
        provider: AgentProvider,
        now: TimeInterval,
        source: UsageDataSource = .statusLine
    ) -> AgentUsageSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        // Support top-level `rate_limits`, nested `quota.rate_limits`, or direct `five_hour`/`seven_day`
        let rateLimits = (root["rate_limits"] as? [String: Any])
            ?? ((root["quota"] as? [String: Any])?["rate_limits"] as? [String: Any])
            ?? root

        let fiveObj = (rateLimits["five_hour"] as? [String: Any])
            ?? (rateLimits["session"] as? [String: Any])
            ?? (rateLimits["primary"] as? [String: Any])
        let weekObj = (rateLimits["seven_day"] as? [String: Any])
            ?? (rateLimits["weekly"] as? [String: Any])
            ?? (rateLimits["secondary"] as? [String: Any])

        let five = fiveObj.flatMap { parseWindowObject($0, defaultMinutes: 300, now: now) }
        let week = weekObj.flatMap { parseWindowObject($0, defaultMinutes: 10080, now: now) }

        guard five != nil || week != nil else { return nil }
        return AgentUsageSnapshot(
            provider: provider,
            fiveHour: five,
            weekly: week,
            updatedAt: now,
            source: source
        )
    }

    /// Scans the tail of a Codex session `.jsonl` file (newline-delimited JSON) from newest
    /// to oldest line and extracts the latest `payload.rate_limits` (`primary` & `secondary`).
    /// Never reads or stores prompt/assistant text.
    public static func parseCodexSessionJSONL(_ text: String, now: TimeInterval) -> AgentUsageSnapshot? {
        let lines = text.split(whereSeparator: \.isNewline)
        for rawLine in lines.reversed() {
            guard rawLine.contains("rate_limits") else { continue }
            guard let data = rawLine.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let payload = (obj["payload"] as? [String: Any]) ?? obj
            guard let rateLimits = payload["rate_limits"] as? [String: Any] else { continue }

            var fiveHour: UsageWindowSnapshot?
            var weekly: UsageWindowSnapshot?

            for key in ["primary", "secondary"] {
                guard let winObj = rateLimits[key] as? [String: Any] else { continue }
                let defaultMins = (key == "primary") ? 300 : 10080
                guard let parsed = parseWindowObject(winObj, defaultMinutes: defaultMins, now: now) else { continue }
                if parsed.windowMinutes <= 480 {
                    fiveHour = parsed
                } else {
                    weekly = parsed
                }
            }

            if fiveHour != nil || weekly != nil {
                let eventTimestamp = parseTimestamp(obj["timestamp"]) ?? now
                return AgentUsageSnapshot(
                    provider: .codex,
                    fiveHour: fiveHour,
                    weekly: weekly,
                    updatedAt: eventTimestamp,
                    source: .sessionLog
                )
            }
        }
        return nil
    }

    private static func parseWindowObject(_ dict: [String: Any], defaultMinutes: Int, now: TimeInterval) -> UsageWindowSnapshot? {
        let usedPct: Double?
        if let v = numericValue(dict["used_percentage"]) ?? numericValue(dict["used_percent"]) ?? numericValue(dict["utilization"]) {
            // Some payloads express utilization as 0...1 vs 0...100
            usedPct = (v > 0 && v <= 1.0 && dict["utilization"] != nil && dict["used_percentage"] == nil && dict["used_percent"] == nil)
                ? v * 100.0
                : v
        } else if let rem = numericValue(dict["remaining_fraction"]) {
            usedPct = (1.0 - min(1.0, max(0.0, rem))) * 100.0
        } else if let remPct = numericValue(dict["remaining_percentage"]) ?? numericValue(dict["remaining_percent"]) {
            usedPct = 100.0 - remPct
        } else {
            usedPct = nil
        }

        guard let pct = usedPct else { return nil }

        let resetsAt: TimeInterval?
        if let ts = parseTimestamp(dict["resets_at"]) ?? parseTimestamp(dict["reset_at"]) {
            resetsAt = ts
        } else if let resetIn = numericValue(dict["reset_in_seconds"]) ?? numericValue(dict["resets_in_seconds"]) {
            resetsAt = now + resetIn
        } else {
            resetsAt = nil
        }

        let mins = Int(numericValue(dict["window_minutes"]) ?? Double(defaultMinutes))
        return UsageWindowSnapshot(usedPercent: pct, resetsAt: resetsAt, windowMinutes: mins)
    }

    private static func numericValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func parseTimestamp(_ raw: Any?) -> TimeInterval? {
        if let n = numericValue(raw) {
            // Handle milliseconds vs seconds
            return n > 10_000_000_000 ? (n / 1000.0) : n
        }
        if let str = raw as? String {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: str) { return d.timeIntervalSince1970 }
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: str) { return d.timeIntervalSince1970 }
        }
        return nil
    }
}
