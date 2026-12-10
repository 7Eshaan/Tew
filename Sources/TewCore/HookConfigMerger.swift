import Foundation

public struct HookConfigFileChange: Sendable, Equatable, Identifiable {
    public var id: String { targetURL.path }
    public let provider: AgentProvider
    public let targetURL: URL
    public let existedBefore: Bool
    public let originalContent: String
    public let proposedContent: String
    public let summary: String
}

/// Safely previews, merges, backs up, and cleanly removes Tew lifecycle hooks
/// for Claude Code (`~/.claude/settings.json`), Codex (`~/.codex/hooks.json`),
/// and Cursor (`~/.cursor/hooks.json`) without overwriting existing user hooks.
public enum HookConfigMerger {
    public static let hookMarker = "# tew-managed-hook"

    public static func defaultConfigURL(for provider: AgentProvider, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        switch provider {
        case .claudeCode:
            homeDirectory.appendingPathComponent(".claude/settings.json")
        case .codex:
            homeDirectory.appendingPathComponent(".codex/hooks.json")
        case .cursor:
            homeDirectory.appendingPathComponent(".cursor/hooks.json")
        }
    }

    public static func hookCommand(hookExecutablePath: String, provider: AgentProvider, state: AgentLifecycleState) -> String {
        let escaped = hookExecutablePath.replacingOccurrences(of: "\"", with: "\\\"")
        return "[ -x \"\(escaped)\" ] && \"\(escaped)\" \(provider.rawValue) \(state.rawValue) >/dev/null 2>&1 || true \(hookMarker)"
    }

    public static func isTewCommand(_ command: String) -> Bool {
        command.contains(hookMarker) || command.contains("TewHook")
    }

    // MARK: - Preview Install / Uninstall

    public static func previewInstall(
        for provider: AgentProvider,
        hookExecutablePath: String,
        configURL: URL? = nil
    ) throws -> HookConfigFileChange {
        let url = configURL ?? defaultConfigURL(for: provider)
        let existed = FileManager.default.fileExists(atPath: url.path)
        let original = existed ? (try String(contentsOf: url, encoding: .utf8)) : ""
        let merged = try mergeJSON(original: original, provider: provider, hookExecutablePath: hookExecutablePath)

        let summary: String
        switch provider {
        case .claudeCode:
            summary = "Adds non-blocking Tew hooks for UserPromptSubmit, PreToolUse, Notification, Stop, and SessionEnd into \(url.path)."
        case .codex:
            summary = "Adds non-blocking Tew hooks for UserPromptSubmit, PreToolUse, PermissionRequest, Stop, and SessionEnd into \(url.path)."
        case .cursor:
            summary = "Adds non-blocking Tew hooks for beforeSubmitPrompt, beforeShellExecution, afterFileEdit, and stop into \(url.path)."
        }

        return HookConfigFileChange(
            provider: provider,
            targetURL: url,
            existedBefore: existed,
            originalContent: original.isEmpty ? "(new file)" : original,
            proposedContent: merged,
            summary: summary
        )
    }

    public static func previewRemove(
        for provider: AgentProvider,
        configURL: URL? = nil
    ) throws -> HookConfigFileChange {
        let url = configURL ?? defaultConfigURL(for: provider)
        let existed = FileManager.default.fileExists(atPath: url.path)
        let original = existed ? (try String(contentsOf: url, encoding: .utf8)) : ""
        let cleaned = existed ? try removeTewHooksFromJSON(original: original, provider: provider) : ""

        return HookConfigFileChange(
            provider: provider,
            targetURL: url,
            existedBefore: existed,
            originalContent: original,
            proposedContent: cleaned,
            summary: "Removes only Tew-managed hook entries from \(url.path) while preserving all existing settings and hooks."
        )
    }

    public static func isInstalled(for provider: AgentProvider, configURL: URL? = nil) -> Bool {
        let url = configURL ?? defaultConfigURL(for: provider)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return false }
        return isTewCommand(text)
    }

    // MARK: - Apply with Backup

    @discardableResult
    public static func applyChange(_ change: HookConfigFileChange, backupDirectory: URL) throws -> URL? {
        try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        var backupURL: URL? = nil

        if change.existedBefore && FileManager.default.fileExists(atPath: change.targetURL.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let bURL = backupDirectory.appendingPathComponent("\(change.provider.rawValue)-\(change.targetURL.lastPathComponent).\(stamp).bak")
            try FileManager.default.copyItem(at: change.targetURL, to: bURL)
            backupURL = bURL
        }

        let parent = change.targetURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try change.proposedContent.write(to: change.targetURL, atomically: true, encoding: .utf8)
        return backupURL
    }

    // MARK: - JSON Merge & Removal

    public static func mergeJSON(original: String, provider: AgentProvider, hookExecutablePath: String) throws -> String {
        var root = try parseJSONObject(original)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]

        switch provider {
        case .claudeCode:
            let mappings: [(String, AgentLifecycleState)] = [
                ("UserPromptSubmit", .working),
                ("PreToolUse", .working),
                ("Notification", .needsYou),
                ("Stop", .done),
                ("SessionEnd", .idle)
            ]
            for (eventName, state) in mappings {
                let cmd = hookCommand(hookExecutablePath: hookExecutablePath, provider: provider, state: state)
                hooks[eventName] = appendMatcherEntryIfMissing(existing: hooks[eventName] as? [[String: Any]] ?? [], command: cmd)
            }

        case .codex:
            let mappings: [(String, AgentLifecycleState)] = [
                ("UserPromptSubmit", .working),
                ("PreToolUse", .working),
                ("PermissionRequest", .needsYou),
                ("Stop", .done),
                ("SessionEnd", .idle)
            ]
            for (eventName, state) in mappings {
                let cmd = hookCommand(hookExecutablePath: hookExecutablePath, provider: provider, state: state)
                hooks[eventName] = appendMatcherEntryIfMissing(existing: hooks[eventName] as? [[String: Any]] ?? [], command: cmd)
            }

        case .cursor:
            if root["version"] == nil {
                root["version"] = 1
            }
            let mappings: [(String, AgentLifecycleState)] = [
                ("beforeSubmitPrompt", .working),
                ("beforeShellExecution", .working),
                ("afterFileEdit", .working),
                ("stop", .done)
            ]
            for (eventName, state) in mappings {
                let cmd = hookCommand(hookExecutablePath: hookExecutablePath, provider: provider, state: state)
                hooks[eventName] = appendCursorEntryIfMissing(existing: hooks[eventName] as? [[String: Any]] ?? [], command: cmd)
            }
        }

        root["hooks"] = hooks
        return try encodePrettyJSON(root)
    }

    public static func removeTewHooksFromJSON(original: String, provider: AgentProvider) throws -> String {
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "{}\n"
        }
        var root = try parseJSONObject(original)
        guard var hooks = root["hooks"] as? [String: Any] else {
            return original
        }

        for (eventName, rawValue) in hooks {
            guard let entries = rawValue as? [[String: Any]] else { continue }
            let filtered: [[String: Any]]

            switch provider {
            case .claudeCode, .codex:
                filtered = entries.compactMap { entry in
                    guard let innerHooks = entry["hooks"] as? [[String: Any]] else {
                        return entry
                    }
                    let remaining = innerHooks.filter { item in
                        guard let cmd = item["command"] as? String else { return true }
                        return !isTewCommand(cmd)
                    }
                    if remaining.isEmpty {
                        return nil
                    }
                    var updated = entry
                    updated["hooks"] = remaining
                    return updated
                }

            case .cursor:
                filtered = entries.filter { entry in
                    guard let cmd = entry["command"] as? String else { return true }
                    return !isTewCommand(cmd)
                }
            }

            if filtered.isEmpty {
                hooks.removeValue(forKey: eventName)
            } else {
                hooks[eventName] = filtered
            }
        }

        if hooks.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = hooks
        }
        return try encodePrettyJSON(root)
    }

    private static func appendMatcherEntryIfMissing(existing: [[String: Any]], command: String) -> [[String: Any]] {
        let cleaned = existing.filter { entry in
            guard let inner = entry["hooks"] as? [[String: Any]] else { return true }
            return !inner.contains { ($0["command"] as? String).map(isTewCommand) ?? false }
        }
        let tewEntry: [String: Any] = [
            "matcher": "",
            "hooks": [
                [
                    "type": "command",
                    "command": command
                ]
            ]
        ]
        return cleaned + [tewEntry]
    }

    private static func appendCursorEntryIfMissing(existing: [[String: Any]], command: String) -> [[String: Any]] {
        let cleaned = existing.filter { entry in
            guard let cmd = entry["command"] as? String else { return true }
            return !isTewCommand(cmd)
        }
        let tewEntry: [String: Any] = [
            "command": command
        ]
        return cleaned + [tewEntry]
    }

    private static func parseJSONObject(_ text: String) throws -> [String: Any] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [:] }
        guard let data = trimmed.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "TewHookConfig", code: 1, userInfo: [NSLocalizedDescriptionKey: "Existing config file is not a valid JSON object."])
        }
        return obj
    }

    private static func encodePrettyJSON(_ obj: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        guard let str = String(data: data, encoding: .utf8) else {
            return "{}\n"
        }
        return str + "\n"
    }
}
