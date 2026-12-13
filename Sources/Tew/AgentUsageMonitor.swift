import Foundation
import TewCore

/// Local-first, zero-Keychain, zero-network, zero-subprocess monitor for AI coding agent usage limits.
/// - Codex: tails the newest `~/.codex/sessions/**/*.jsonl` read-only when its mtime/size changes.
/// - Claude Code & Antigravity: receives instant numeric `rate_limits` datagrams via `statusLine` -> `agent.sock`.
@MainActor
final class AgentUsageMonitor: ObservableObject {
    @Published private(set) var snapshots: [AgentUsageSnapshot] = [] {
        didSet {
            onSnapshotsChanged?(snapshots)
        }
    }
    @Published private(set) var isPreviewing: Bool = false

    /// Called on every snapshot update or periodic tick so menu bar rings stay fresh
    /// (including automatic reset to 0% once a window's `resetsAt` passes).
    var onSnapshotsChanged: (([AgentUsageSnapshot]) -> Void)?

    private let store: AgentUsageStore
    private let isEphemeral: Bool
    private var isActive: Bool = false
    private var isSleeping: Bool = false
    private var pollTimer: Timer?
    private var refreshTask: Task<Void, Never>?

    private var lastCodexPath: String?
    private var lastCodexMtime: TimeInterval = 0
    private var lastCodexSize: UInt64 = 0

    init(ephemeral: Bool = false) {
        self.isEphemeral = ephemeral
        let persisted = ephemeral ? [] : TewStorage.loadAgentUsageSnapshots()
        self.store = AgentUsageStore(persisted: persisted)
        self.snapshots = store.snapshots()
    }

    func shutdown() {
        pollTimer?.invalidate()
        pollTimer = nil
        refreshTask?.cancel()
        refreshTask = nil
        persist()
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active {
            refreshNow()
            updateTimer()
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
            refreshTask?.cancel()
            refreshTask = nil
        }
    }

    func setSleeping(_ sleeping: Bool) {
        guard isSleeping != sleeping else { return }
        isSleeping = sleeping
        updateTimer()
    }

    func ingest(_ packet: AgentUsagePacket) {
        guard let snap = packet.toSnapshot() else { return }
        if isPreviewing {
            store.clearPreviewSnapshots()
            isPreviewing = false
        }
        store.update(snap)
        snapshots = store.snapshots()
        persist()
    }

    func refreshNow() {
        guard isActive else { return }
        refreshTask?.cancel()

        let prevPath = lastCodexPath
        let prevMtime = lastCodexMtime
        let prevSize = lastCodexSize
        let now = Date().timeIntervalSince1970

        refreshTask = Task.detached(priority: .utility) { [weak self] in
            let codexResult = Self.readLatestCodexUsage(
                prevPath: prevPath,
                prevMtime: prevMtime,
                prevSize: prevSize,
                now: now
            )

            await MainActor.run { [weak self] in
                guard let self, let codexResult else { return }
                self.lastCodexPath = codexResult.path
                self.lastCodexMtime = codexResult.mtime
                self.lastCodexSize = codexResult.size
                if let snap = codexResult.snapshot {
                    if self.isPreviewing {
                        self.store.clearPreviewSnapshots()
                        self.isPreviewing = false
                    }
                    self.store.update(snap)
                    self.snapshots = self.store.snapshots()
                    self.persist()
                }
            }
        }
    }

    /// Populates realistic sample 5h & weekly usage rings for live UI previewing.
    func togglePreview() {
        if isPreviewing {
            clearPreview()
            return
        }
        let now = Date().timeIntervalSince1970
        store.update(AgentUsageSnapshot(
            provider: .claudeCode,
            fiveHour: UsageWindowSnapshot(usedPercent: 42, resetsAt: now + 2 * 3600 + 18 * 60, windowMinutes: 300),
            weekly: UsageWindowSnapshot(usedPercent: 64, resetsAt: now + 3 * 86400 + 5 * 3600, windowMinutes: 10080),
            updatedAt: now,
            source: .preview
        ))
        store.update(AgentUsageSnapshot(
            provider: .codex,
            fiveHour: UsageWindowSnapshot(usedPercent: 78, resetsAt: now + 1 * 3600 + 42 * 60, windowMinutes: 300),
            weekly: UsageWindowSnapshot(usedPercent: 46, resetsAt: now + 4 * 86400 + 11 * 3600, windowMinutes: 10080),
            updatedAt: now,
            source: .preview
        ))
        store.update(AgentUsageSnapshot(
            provider: .antigravity,
            fiveHour: UsageWindowSnapshot(usedPercent: 19, resetsAt: now + 4 * 3600 + 10 * 60, windowMinutes: 300),
            weekly: UsageWindowSnapshot(usedPercent: 31, resetsAt: now + 5 * 86400 + 2 * 3600, windowMinutes: 10080),
            updatedAt: now,
            source: .preview
        ))
        isPreviewing = true
        snapshots = store.snapshots()
    }

    func clearPreview() {
        store.clearPreviewSnapshots()
        isPreviewing = false
        snapshots = store.snapshots()
    }

    private func updateTimer() {
        if isActive && !isSleeping {
            guard pollTimer == nil else { return }
            let t = Timer(timeInterval: 20.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refreshNow()
                    if !self.snapshots.isEmpty {
                        self.onSnapshotsChanged?(self.snapshots)
                    }
                }
            }
            t.tolerance = 5.0
            RunLoop.main.add(t, forMode: .common)
            pollTimer = t
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private func persist() {
        guard !isEphemeral else { return }
        TewStorage.saveAgentUsageSnapshots(store.exportPersisted())
    }

    // MARK: - Codex Local Session Log Tail Reader (Zero-Config, Read-Only)

    private struct CodexReadResult: Sendable {
        let path: String
        let mtime: TimeInterval
        let size: UInt64
        let snapshot: AgentUsageSnapshot?
    }

    private nonisolated static func readLatestCodexUsage(
        prevPath: String?,
        prevMtime: TimeInterval,
        prevSize: UInt64,
        now: TimeInterval
    ) -> CodexReadResult? {
        let fm = FileManager.default
        let sessionsRoot = fm.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions", isDirectory: true)
        guard fm.fileExists(atPath: sessionsRoot.path) else { return nil }

        guard let enumerator = fm.enumerator(
            at: sessionsRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        var newestURL: URL?
        var newestMtime: TimeInterval = 0
        var newestSize: UInt64 = 0

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "jsonl" else { continue }
            guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]),
                  vals.isRegularFile == true else { continue }
            let mtime = vals.contentModificationDate?.timeIntervalSince1970 ?? 0
            if mtime > newestMtime {
                newestMtime = mtime
                newestURL = fileURL
                newestSize = UInt64(vals.fileSize ?? 0)
            }
        }

        guard let target = newestURL else { return nil }
        if target.path == prevPath && abs(newestMtime - prevMtime) < 0.001 && newestSize == prevSize {
            return nil // unchanged: zero I/O
        }

        guard let handle = try? FileHandle(forReadingFrom: target) else { return nil }
        defer { try? handle.close() }

        let maxTail: UInt64 = 96 * 1024
        if newestSize > maxTail {
            try? handle.seek(toOffset: newestSize - maxTail)
        }
        guard let data = try? handle.readToEnd(),
              let text = String(data: data, encoding: .utf8) else {
            return CodexReadResult(path: target.path, mtime: newestMtime, size: newestSize, snapshot: nil)
        }

        let snap = AgentUsageParser.parseCodexSessionJSONL(text, now: now)
        return CodexReadResult(path: target.path, mtime: newestMtime, size: newestSize, snapshot: snap)
    }
}
