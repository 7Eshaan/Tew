import Foundation

public enum AgentProvider: String, CaseIterable, Codable, Sendable, Identifiable {
    case claudeCode = "claude"
    case codex = "codex"
    case cursor = "cursor"
    case antigravity = "antigravity"
    case opencode = "opencode"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .antigravity: "Antigravity"
        case .opencode: "OpenCode"
        }
    }
}

public enum AgentLifecycleState: String, Codable, Sendable, Equatable {
    case idle
    case working
    case needsYou
    case done

    public var displayName: String {
        switch self {
        case .idle: "Idle"
        case .working: "Working"
        case .needsYou: "Needs You"
        case .done: "Done"
        }
    }
}

public struct AgentHookPacket: Codable, Sendable, Equatable {
    public let provider: AgentProvider
    public let state: AgentLifecycleState
    public let sessionKey: String
    public let pid: Int32
    public let timestamp: TimeInterval

    public init(
        provider: AgentProvider,
        state: AgentLifecycleState,
        sessionKey: String,
        pid: Int32,
        timestamp: TimeInterval
    ) {
        self.provider = provider
        self.state = state
        self.sessionKey = sessionKey
        self.pid = pid
        self.timestamp = timestamp
    }
}

public struct ActiveAgentSession: Sendable, Equatable, Identifiable {
    public var id: String { "\(provider.rawValue):\(sessionKey)" }
    public let provider: AgentProvider
    public let sessionKey: String
    public let pid: Int32
    public var state: AgentLifecycleState
    public let startedAt: TimeInterval
    public var lastEventAt: TimeInterval

    public func elapsedSeconds(at now: TimeInterval) -> TimeInterval {
        max(0, now - startedAt)
    }
}

public struct AgentActivitySnapshot: Sendable, Equatable {
    public let overallState: AgentLifecycleState
    public let activeSessions: [ActiveAgentSession]
    public let totalAgentSecondsToday: TimeInterval
}

/// Tracks active AI coding agent sessions, elapsed times, and daily agent time.
/// Thread-safe: all mutable state is protected by a single lock (like
/// `KeystrokeCounter`), so packets may be handled from any thread.
public final class AgentSessionTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [String: ActiveAgentSession] = [:]
    private var accumulatedSecondsByDay: [String: TimeInterval] = [:]
    private var lastSweepTime: TimeInterval?
    private var doneHoldUntil: TimeInterval = 0
    private var calendar: Calendar

    public init(persistedDailySeconds: [String: TimeInterval] = [:], calendar: Calendar = .current) {
        self.accumulatedSecondsByDay = persistedDailySeconds
        self.calendar = calendar
    }

    public func handle(_ packet: AgentHookPacket) {
        lock.lock()
        defer { lock.unlock() }
        advanceClock(to: packet.timestamp)
        let key = "\(packet.provider.rawValue):\(packet.sessionKey)"

        switch packet.state {
        case .working, .needsYou:
            if var existing = sessions[key] {
                existing.state = packet.state
                existing.lastEventAt = packet.timestamp
                sessions[key] = existing
            } else {
                sessions[key] = ActiveAgentSession(
                    provider: packet.provider,
                    sessionKey: packet.sessionKey,
                    pid: packet.pid,
                    state: packet.state,
                    startedAt: packet.timestamp,
                    lastEventAt: packet.timestamp
                )
            }
        case .done:
            sessions.removeValue(forKey: key)
            doneHoldUntil = max(doneHoldUntil, packet.timestamp + 2.2)
        case .idle:
            sessions.removeValue(forKey: key)
        }
    }

    /// Removes dead/stale sessions whose process exited without firing a stop/end hook.
    public func pruneDeadSessions(isPIDAlive: (Int32) -> Bool, now: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        advanceClock(to: now)
        sessions = sessions.filter { _, session in
            // Keep simulated sessions (pid <= 0) until timeout/clear; check real PIDs
            if session.pid <= 0 {
                return (now - session.lastEventAt) < 1800
            }
            return isPIDAlive(session.pid) && (now - session.lastEventAt) < 3600
        }
    }

    public func clearAll(at now: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        advanceClock(to: now)
        sessions.removeAll()
        doneHoldUntil = 0
    }

    public func snapshot(at now: TimeInterval) -> AgentActivitySnapshot {
        lock.lock()
        defer { lock.unlock() }
        advanceClock(to: now)
        pruneDailySeconds(now: now)
        let sorted = sessions.values.sorted { $0.startedAt < $1.startedAt }

        let overall: AgentLifecycleState
        if sorted.contains(where: { $0.state == .needsYou }) {
            overall = .needsYou
        } else if sorted.contains(where: { $0.state == .working }) {
            overall = .working
        } else if now < doneHoldUntil {
            overall = .done
        } else {
            overall = .idle
        }

        let dayKey = KeystrokeCounter.dayKey(for: Date(timeIntervalSince1970: now), calendar: calendar)
        return AgentActivitySnapshot(
            overallState: overall,
            activeSessions: sorted,
            totalAgentSecondsToday: accumulatedSecondsByDay[dayKey] ?? 0
        )
    }

    public func exportDailySeconds() -> [String: TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return accumulatedSecondsByDay
    }

    /// Drops daily totals far in the past so the persisted dictionaries stay
    /// bounded. Day keys are zero-padded `YYYY-MM-DD`, so lexicographic
    /// comparison against the cutoff key is chronological. Caller holds lock.
    private func pruneDailySeconds(now: TimeInterval) {
        let cutoffDate = Date(timeIntervalSince1970: now).addingTimeInterval(-800 * 24 * 60 * 60)
        let cutoffKey = KeystrokeCounter.dayKey(for: cutoffDate, calendar: calendar)
        accumulatedSecondsByDay = accumulatedSecondsByDay.filter { $0.key >= cutoffKey }
    }

    /// Caller must hold `lock`.
    private func advanceClock(to now: TimeInterval) {
        defer { lastSweepTime = now }
        guard let prev = lastSweepTime, now > prev else { return }
        let delta = min(now - prev, 60.0)
        // Credit time if at least one session is actively working or waiting
        if sessions.values.contains(where: { $0.state == .working || $0.state == .needsYou }) {
            let dayKey = KeystrokeCounter.dayKey(for: Date(timeIntervalSince1970: now), calendar: calendar)
            accumulatedSecondsByDay[dayKey, default: 0] += delta
        }
    }
}
