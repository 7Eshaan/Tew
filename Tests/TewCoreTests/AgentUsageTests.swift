import Foundation
import Testing
@testable import TewCore

@Suite("Agent Usage Limits & Local Telemetry")
struct AgentUsageTests {
    @Test("Parses Claude Code statusLine rate_limits JSON cleanly")
    func parsesClaudeStatusLine() {
        let json = """
        {
          "session_id": "abc123",
          "workspace": { "current_dir": "/tmp/secret-project" },
          "rate_limits": {
            "five_hour": {
              "used_percentage": 42.5,
              "resets_at": 1738425600
            },
            "seven_day": {
              "used_percentage": 68.0,
              "resets_at": 1738857600
            }
          }
        }
        """.data(using: .utf8)!

        let now: TimeInterval = 1_738_420_000
        let snap = AgentUsageParser.parseStatusLineJSON(json, provider: .claudeCode, now: now)
        #expect(snap != nil)
        #expect(snap?.provider == .claudeCode)
        #expect(snap?.fiveHour?.usedPercent == 42.5)
        #expect(snap?.fiveHour?.resetsAt == 1_738_425_600)
        #expect(snap?.weekly?.usedPercent == 68.0)
        #expect(snap?.weekly?.resetsAt == 1_738_857_600)
    }

    @Test("Parses Antigravity statusLine JSON with ISO-8601 resets and remaining_fraction")
    func parsesAntigravityStatusLine() {
        let json = """
        {
          "product": "antigravity",
          "rate_limits": {
            "five_hour": {
              "remaining_fraction": 0.75,
              "resets_at": "2026-12-13T20:00:00Z"
            },
            "seven_day": {
              "used_percentage": 31.0,
              "reset_in_seconds": 86400
            }
          }
        }
        """.data(using: .utf8)!

        let now: TimeInterval = 1_797_180_000
        let snap = AgentUsageParser.parseStatusLineJSON(json, provider: .antigravity, now: now)
        #expect(snap != nil)
        #expect(snap?.provider == .antigravity)
        #expect(abs((snap?.fiveHour?.usedPercent ?? 0) - 25.0) < 0.01)
        #expect(snap?.fiveHour?.resetsAt != nil)
        #expect(snap?.weekly?.usedPercent == 31.0)
        #expect(snap?.weekly?.resetsAt == now + 86400)
    }

    @Test("Parses latest rate_limits entry from Codex session JSONL tail")
    func parsesCodexJSONLTail() {
        let jsonl = """
        {"timestamp":"2026-12-13T10:00:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":12,"window_minutes":300,"resets_at":1797200000},"secondary":{"used_percent":20,"window_minutes":10080,"resets_at":1797600000}}}}
        {"timestamp":"2026-12-13T10:05:00Z","type":"message","payload":{"text":"hello world"}}
        {"timestamp":"2026-12-13T10:10:00Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":78.5,"window_minutes":300,"resets_at":1797210000},"secondary":{"used_percent":44.0,"window_minutes":10080,"resets_at":1797610000}}}}
        """

        let snap = AgentUsageParser.parseCodexSessionJSONL(jsonl, now: 1_797_200_000)
        #expect(snap != nil)
        #expect(snap?.provider == .codex)
        #expect(snap?.source == .sessionLog)
        #expect(snap?.fiveHour?.usedPercent == 78.5)
        #expect(snap?.weekly?.usedPercent == 44.0)
    }

    @Test("Usage window automatically resets to 0 once resetsAt passes and formats countdowns")
    func windowAutoResetsAndFormatsCountdown() {
        let resetsAt: TimeInterval = 1_750_000_000
        let win = UsageWindowSnapshot(usedPercent: 84, resetsAt: resetsAt, windowMinutes: 300)

        #expect(win.effectiveUsedPercent(at: resetsAt - 3700) == 84)
        #expect(win.formattedResetCountdown(at: resetsAt - 3720) == "1h 2m")
        #expect(win.effectiveUsedPercent(at: resetsAt + 10) == 0)
        #expect(win.formattedResetCountdown(at: resetsAt + 10) == "Reset")
    }

    @Test("Claude Code statusLine bridge wraps existing user statusLine and restores it on removal")
    func claudeStatusLineChainAndRestore() throws {
        let original = """
        {
          "model": "claude-sonnet-4-6",
          "statusLine": {
            "type": "command",
            "command": "~/.claude/my-statusline.sh --compact"
          }
        }
        """

        let merged = try HookConfigMerger.mergeUsageBridgeJSON(
            original: original,
            provider: .claudeCode,
            hookExecutablePath: "/Users/test/Library/Application Support/Tew/tew-hook"
        )
        #expect(merged.contains(HookConfigMerger.statusLineMarker))
        #expect(merged.contains("--statusline claude"))
        #expect(merged.contains("--chain"))
        #expect(merged.contains("claude-sonnet-4-6"))

        // Idempotent double-install preserves the original chained command without nesting
        let mergedTwice = try HookConfigMerger.mergeUsageBridgeJSON(
            original: merged,
            provider: .claudeCode,
            hookExecutablePath: "/Users/test/Library/Application Support/Tew/tew-hook"
        )
        #expect(mergedTwice == merged)

        // Removing the usage bridge restores the user's exact original statusLine command!
        let restored = try HookConfigMerger.removeUsageBridgeFromJSON(original: merged)
        #expect(restored.contains("~/.claude/my-statusline.sh --compact"))
        #expect(!restored.contains(HookConfigMerger.statusLineMarker))
        #expect(!restored.contains("--statusline"))
    }

    @Test("Antigravity statusLine bridge sets stack_with_default and does not collide with lifecycle hook detection")
    func antigravityStatusLineMergeAndIsolation() throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TewUsageBridgeTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let target = tempRoot.appendingPathComponent("settings.json")
        let change = try HookConfigMerger.previewInstallUsageBridge(
            for: .antigravity,
            hookExecutablePath: "/Applications/Tew.app/Contents/MacOS/TewHook",
            configURL: target
        )
        #expect(change.proposedContent.contains("stack_with_default"))
        #expect(change.proposedContent.contains("--statusline antigravity"))

        _ = try HookConfigMerger.applyChange(change, backupDirectory: tempRoot.appendingPathComponent("Backups"))
        #expect(HookConfigMerger.isUsageBridgeInstalled(for: .antigravity, configURL: target))
        // StatusLine-only file must NOT falsely trigger lifecycle hook installed check
        #expect(!HookConfigMerger.isInstalled(for: .antigravity, configURL: target))

        let removeChange = try HookConfigMerger.previewRemoveUsageBridge(for: .antigravity, configURL: target)
        _ = try HookConfigMerger.applyChange(removeChange, backupDirectory: tempRoot.appendingPathComponent("Backups"))
        #expect(!HookConfigMerger.isUsageBridgeInstalled(for: .antigravity, configURL: target))
    }

    @Test("AgentUsageStore never persists preview snapshots")
    func storeExcludesPreviewFromPersistence() {
        let store = AgentUsageStore()
        let now: TimeInterval = 1_750_000_000
        store.update(AgentUsageSnapshot(
            provider: .claudeCode,
            fiveHour: UsageWindowSnapshot(usedPercent: 30, resetsAt: now + 3600, windowMinutes: 300),
            weekly: nil,
            updatedAt: now,
            source: .statusLine
        ))
        store.update(AgentUsageSnapshot(
            provider: .codex,
            fiveHour: UsageWindowSnapshot(usedPercent: 80, resetsAt: now + 3600, windowMinutes: 300),
            weekly: nil,
            updatedAt: now,
            source: .preview
        ))

        #expect(store.snapshots().count == 2)
        #expect(store.exportPersisted().count == 1)
        #expect(store.exportPersisted().first?.provider == .claudeCode)

        store.clearPreviewSnapshots()
        #expect(store.snapshots().count == 1)
    }

    @Test("TewPreferences persists per-provider menuBarUsageProviders independently of keystroke count")
    func menuBarUsageProvidersPersistenceAndLegacyDecode() throws {
        var prefs = TewPreferences()
        #expect(prefs.menuBarUsageProviders.isEmpty)
        #expect(!prefs.showKeystrokeCountInMenuBar)

        prefs.menuBarUsageProviders = [.claudeCode, .codex]
        prefs.showKeystrokeCountInMenuBar = false
        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(TewPreferences.self, from: encoded)
        #expect(decoded.menuBarUsageProviders == [.claudeCode, .codex])
        #expect(!decoded.showKeystrokeCountInMenuBar)

        // Legacy payload lacking menuBarUsageProviders still decodes cleanly
        let legacyJSON = #"{"petName":"Miso","showKeystrokeCountInMenuBar":true}"#.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(TewPreferences.self, from: legacyJSON)
        #expect(legacy.petName == "Miso")
        #expect(legacy.showKeystrokeCountInMenuBar)
        #expect(legacy.menuBarUsageProviders.isEmpty)
    }
}
