import Foundation
import Testing
@testable import TewCore

@Suite("Hook Config Merging & Agent Session Tracking")
struct HookConfigMergerTests {
    @Test("Claude Code merge preserves existing settings and user hooks, and removes cleanly")
    func claudeMergeAndRemove() throws {
        let original = """
        {
          "model": "claude-sonnet-4-5",
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "/usr/local/bin/my-guard"
                  }
                ]
              }
            ],
            "Stop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "echo user-stop"
                  }
                ]
              }
            ]
          }
        }
        """

        let merged = try HookConfigMerger.mergeJSON(
            original: original,
            provider: .claudeCode,
            hookExecutablePath: "/Applications/Tew.app/Contents/MacOS/TewHook"
        )

        #expect(merged.contains("/usr/local/bin/my-guard"))
        #expect(merged.contains("echo user-stop"))
        #expect(merged.contains("claude-sonnet-4-5"))
        #expect(merged.contains("UserPromptSubmit"))
        #expect(merged.contains("Notification"))
        #expect(merged.contains(HookConfigMerger.hookMarker))

        // Idempotent second merge should not duplicate Tew entries
        let mergedTwice = try HookConfigMerger.mergeJSON(
            original: merged,
            provider: .claudeCode,
            hookExecutablePath: "/Applications/Tew.app/Contents/MacOS/TewHook"
        )
        #expect(mergedTwice == merged)

        // Clean removal strips ONLY Tew entries while keeping user hooks
        let removed = try HookConfigMerger.removeTewHooksFromJSON(original: merged, provider: .claudeCode)
        #expect(removed.contains("/usr/local/bin/my-guard"))
        #expect(removed.contains("echo user-stop"))
        #expect(removed.contains("claude-sonnet-4-5"))
        #expect(!removed.contains(HookConfigMerger.hookMarker))
        #expect(!removed.contains("UserPromptSubmit"))
    }

    @Test("Cursor hooks.json merge preserves version and existing hooks, then removes cleanly")
    func cursorMergeAndRemove() throws {
        let original = """
        {
          "version": 1,
          "hooks": {
            "afterFileEdit": [
              {
                "command": "npm run lint"
              }
            ]
          }
        }
        """

        let merged = try HookConfigMerger.mergeJSON(
            original: original,
            provider: .cursor,
            hookExecutablePath: "/tmp/tew-hook"
        )
        #expect(merged.contains("npm run lint"))
        #expect(merged.contains("beforeSubmitPrompt"))
        #expect(merged.contains("beforeShellExecution"))
        #expect(merged.contains("stop"))

        let removed = try HookConfigMerger.removeTewHooksFromJSON(original: merged, provider: .cursor)
        #expect(removed.contains("npm run lint"))
        #expect(!removed.contains(HookConfigMerger.hookMarker))
        #expect(!removed.contains("beforeSubmitPrompt"))
    }

    @Test("Codex hooks.json creates clean config from scratch and backs up on apply")
    func codexPreviewApplyAndBackup() throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TewHookTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let target = tempRoot.appendingPathComponent("hooks.json")
        let backupDir = tempRoot.appendingPathComponent("Backups")
        try "{\"hooks\":{\"Stop\":[{\"matcher\":\"\",\"hooks\":[{\"type\":\"command\",\"command\":\"say done\"}]}]}}"
            .write(to: target, atomically: true, encoding: .utf8)

        let change = try HookConfigMerger.previewInstall(
            for: .codex,
            hookExecutablePath: "/tmp/tew-hook",
            configURL: target
        )
        #expect(change.existedBefore == true)
        #expect(change.proposedContent.contains("say done"))
        #expect(change.proposedContent.contains("PermissionRequest"))

        let backup = try HookConfigMerger.applyChange(change, backupDirectory: backupDir)
        #expect(backup != nil)
        #expect(FileManager.default.fileExists(atPath: backup!.path))
        #expect(HookConfigMerger.isInstalled(for: .codex, configURL: target))
    }

    @Test("AgentSessionTracker handles multi-session state priority, elapsed time, and pruning")
    func agentSessionTrackerPriorityAndTiming() {
        let tracker = AgentSessionTracker()
        let t0: TimeInterval = 1_700_000_000.0

        tracker.handle(AgentHookPacket(provider: .claudeCode, state: .working, sessionKey: "s1", pid: 1001, timestamp: t0))
        tracker.handle(AgentHookPacket(provider: .codex, state: .needsYou, sessionKey: "s2", pid: 1002, timestamp: t0 + 10))

        let snap1 = tracker.snapshot(at: t0 + 25)
        #expect(snap1.overallState == .needsYou) // needsYou takes priority over working
        #expect(snap1.activeSessions.count == 2)
        #expect(abs(snap1.totalAgentSecondsToday - 25.0) < 0.01)

        // Session s2 finishes -> s1 is still working
        tracker.handle(AgentHookPacket(provider: .codex, state: .done, sessionKey: "s2", pid: 1002, timestamp: t0 + 30))
        let snap2 = tracker.snapshot(at: t0 + 30.5)
        #expect(snap2.overallState == .working)
        #expect(snap2.activeSessions.count == 1)

        // Session s1 exits unexpectedly (dead PID) -> pruned cleanly
        tracker.pruneDeadSessions(isPIDAlive: { _ in false }, now: t0 + 35)
        let snap3 = tracker.snapshot(at: t0 + 35)
        #expect(snap3.activeSessions.isEmpty)
        #expect(snap3.overallState == .idle)
    }

    @Test("Antigravity merge adds the tew group, preserves others, removes cleanly")
    func antigravityMergeAndRemove() throws {
        let original = """
        {
          "my-linter": {
            "PostToolUse": [
              {
                "matcher": "run_command",
                "hooks": [{ "type": "command", "command": "./scripts/lint.sh" }]
              }
            ]
          }
        }
        """

        let merged = try HookConfigMerger.mergeJSON(
            original: original,
            provider: .antigravity,
            hookExecutablePath: "/tmp/tew-hook"
        )
        #expect(merged.contains("my-linter"))
        #expect(merged.contains("./scripts/lint.sh"))
        #expect(merged.contains("\"tew\""))
        #expect(merged.contains("PreInvocation"))
        #expect(merged.contains("PreToolUse"))
        #expect(merged.contains("\"Stop\""))
        #expect(merged.contains("antigravity working"))
        #expect(merged.contains("antigravity done"))
        #expect(merged.contains("decision"))
        #expect(merged.contains(HookConfigMerger.hookMarker))

        // Re-merging replaces the tew group instead of duplicating it.
        let mergedTwice = try HookConfigMerger.mergeJSON(
            original: merged,
            provider: .antigravity,
            hookExecutablePath: "/tmp/tew-hook"
        )
        #expect(mergedTwice == merged)

        let removed = try HookConfigMerger.removeTewHooksFromJSON(original: merged, provider: .antigravity)
        #expect(removed.contains("my-linter"))
        #expect(removed.contains("./scripts/lint.sh"))
        #expect(!removed.contains(HookConfigMerger.hookMarker))
        #expect(!removed.contains("\"tew\""))
    }

    @Test("OpenCode plugin file installs, is detected, and removal deletes it with backup")
    func opencodePluginLifecycle() throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TewOpenCodeTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        // Plugin lives in a plugins/ subdirectory that does not exist yet.
        let target = tempRoot.appendingPathComponent("plugins/tew.js")
        let backupDir = tempRoot.appendingPathComponent("Backups")

        let install = try HookConfigMerger.previewInstall(
            for: .opencode,
            hookExecutablePath: "/tmp/tew-hook",
            configURL: target
        )
        #expect(install.existedBefore == false)
        #expect(install.deletesFileOnApply == false)
        #expect(install.proposedContent.contains(HookConfigMerger.hookMarker))
        #expect(install.proposedContent.contains("opencode"))
        #expect(install.proposedContent.contains("session.status"))
        #expect(install.proposedContent.contains("session.idle"))
        #expect(install.proposedContent.contains("permission.asked"))
        #expect(install.proposedContent.contains("needsYou"))
        #expect(install.proposedContent.contains("export"))

        _ = try HookConfigMerger.applyChange(install, backupDirectory: backupDir)
        #expect(FileManager.default.fileExists(atPath: target.path))
        #expect(HookConfigMerger.isInstalled(for: .opencode, configURL: target))

        let removal = try HookConfigMerger.previewRemove(for: .opencode, configURL: target)
        #expect(removal.deletesFileOnApply == true)
        let backup = try HookConfigMerger.applyChange(removal, backupDirectory: backupDir)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(backup != nil)
        #expect(FileManager.default.fileExists(atPath: backup!.path))
        #expect(!HookConfigMerger.isInstalled(for: .opencode, configURL: target))
    }

    @Test("AgentSessionTracker is safe under concurrent packet handling")
    func agentTrackerConcurrentHandling() {
        let tracker = AgentSessionTracker()
        let t0: TimeInterval = 1_700_000_000.0
        let count = 200
        DispatchQueue.concurrentPerform(iterations: count) { i in
            tracker.handle(AgentHookPacket(
                provider: .claudeCode,
                state: .working,
                sessionKey: "s\(i)",
                pid: Int32(1000 + i),
                timestamp: t0 + Double(i % 10)
            ))
            _ = tracker.snapshot(at: t0 + 20)
        }
        let snap = tracker.snapshot(at: t0 + 20)
        #expect(snap.activeSessions.count == count)
        #expect(snap.overallState == .working)
    }

    @Test("Auto-detects installed AI agent config directories read-only")
    func detectsAvailableProviders() throws {
        let tempHome = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("TewDetectTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }

        #expect(HookConfigMerger.detectAvailableProviders(homeDirectory: tempHome).isEmpty)

        try FileManager.default.createDirectory(at: tempHome.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempHome.appendingPathComponent(".cursor"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempHome.appendingPathComponent(".gemini"), withIntermediateDirectories: true)

        let detected = HookConfigMerger.detectAvailableProviders(homeDirectory: tempHome)
        #expect(detected.contains(.claudeCode))
        #expect(detected.contains(.cursor))
        #expect(detected.contains(.antigravity))
        #expect(!detected.contains(.codex))
    }
}
