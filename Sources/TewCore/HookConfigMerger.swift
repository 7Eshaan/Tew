import Foundation

public struct HookConfigFileChange: Sendable, Equatable, Identifiable {
    public var id: String { targetURL.path }
    public let provider: AgentProvider
    public let targetURL: URL
    public let existedBefore: Bool
    public let originalContent: String
    public let proposedContent: String
    public let summary: String
    /// OpenCode hooks are a standalone plugin file: removal deletes the
    /// file instead of writing `proposedContent` into it.
    public let deletesFileOnApply: Bool

    public init(
        provider: AgentProvider,
        targetURL: URL,
        existedBefore: Bool,
        originalContent: String,
        proposedContent: String,
        summary: String,
        deletesFileOnApply: Bool = false
    ) {
        self.provider = provider
        self.targetURL = targetURL
        self.existedBefore = existedBefore
        self.originalContent = originalContent
        self.proposedContent = proposedContent
        self.summary = summary
        self.deletesFileOnApply = deletesFileOnApply
    }
}

/// Safely previews, merges, backs up, and cleanly removes Tew lifecycle hooks
/// for Claude Code (`~/.claude/settings.json`), Codex (`~/.codex/hooks.json`),
/// Cursor (`~/.cursor/hooks.json`), Antigravity (`~/.gemini/config/hooks.json`),
/// and OpenCode (a plugin file in `~/.config/opencode/plugins/`) without
/// overwriting existing user hooks or plugins.
public enum HookConfigMerger {
    public static let hookMarker = "# tew-managed-hook"
    public static let statusLineMarker = "# tew-managed-statusline"

    public static func defaultConfigURL(for provider: AgentProvider, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        switch provider {
        case .claudeCode:
            return homeDirectory.appendingPathComponent(".claude/settings.json")
        case .codex:
            return homeDirectory.appendingPathComponent(".codex/hooks.json")
        case .cursor:
            return homeDirectory.appendingPathComponent(".cursor/hooks.json")
        case .antigravity:
            // Global hooks file shared by the Antigravity App, IDE, and CLI.
            return homeDirectory.appendingPathComponent(".gemini/config/hooks.json")
        case .opencode:
            // OpenCode auto-loads every .js/.ts file in the global plugins
            // directory. Respect XDG_CONFIG_HOME when set (OpenCode does).
            let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"]
            let base = (xdg.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) })
                ?? homeDirectory.appendingPathComponent(".config", isDirectory: true)
            return base.appendingPathComponent("opencode/plugins/tew.js")
        }
    }

    public static func hookCommand(hookExecutablePath: String, provider: AgentProvider, state: AgentLifecycleState) -> String {
        shellCommand(hookExecutablePath: hookExecutablePath, provider: provider, state: state, trailingJSONOutput: nil)
    }

    /// Non-blocking shell command invoking TewHook. Antigravity expects hook
    /// commands to print a JSON object on stdout, so its commands append a
    /// `printf` of the given JSON (`{}` to allow/no-op).
    static func shellCommand(hookExecutablePath: String, provider: AgentProvider, state: AgentLifecycleState, trailingJSONOutput: String?) -> String {
        let escaped = hookExecutablePath.replacingOccurrences(of: "\"", with: "\\\"")
        var command = "[ -x \"\(escaped)\" ] && \"\(escaped)\" \(provider.rawValue) \(state.rawValue) >/dev/null 2>&1 || true"
        if let trailingJSONOutput {
            command += "; printf '%s' '\(trailingJSONOutput)'"
        }
        return "\(command) \(hookMarker)"
    }

    public static func isTewCommand(_ command: String) -> Bool {
        command.contains(hookMarker) || command.contains("TewHook")
    }

    public static func isTewStatusLineCommand(_ command: String) -> Bool {
        command.contains(statusLineMarker) || (command.contains("TewHook") && command.contains("--statusline"))
            || (command.contains("tew-hook") && command.contains("--statusline"))
    }

    /// Config file where the official `statusLine` telemetry bridge lives
    /// (for providers that stream `rate_limits` via `statusLine` JSON).
    public static func defaultUsageBridgeConfigURL(
        for provider: AgentProvider,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        switch provider {
        case .claudeCode:
            return homeDirectory.appendingPathComponent(".claude/settings.json")
        case .antigravity:
            return homeDirectory.appendingPathComponent(".gemini/antigravity-cli/settings.json")
        case .codex, .cursor, .opencode:
            return nil
        }
    }

    public static func isUsageBridgeInstalled(
        for provider: AgentProvider,
        configURL: URL? = nil
    ) -> Bool {
        guard let url = configURL ?? defaultUsageBridgeConfigURL(for: provider),
              let text = try? String(contentsOf: url, encoding: .utf8),
              let root = try? parseJSONObject(text),
              let sl = root["statusLine"] as? [String: Any],
              let cmd = sl["command"] as? String else {
            return false
        }
        return isTewStatusLineCommand(cmd)
    }

    public static func statusLineCommand(
        hookExecutablePath: String,
        provider: AgentProvider,
        chainedCommand: String? = nil
    ) -> String {
        let escaped = hookExecutablePath.replacingOccurrences(of: "\"", with: "\\\"")
        var cmd = "\"\(escaped)\" --statusline \(provider.rawValue)"
        if let chain = chainedCommand, !chain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let b64 = Data(chain.utf8).base64EncodedString()
            cmd += " --chain \(b64)"
        }
        return "\(cmd) \(statusLineMarker)"
    }

    /// Extracts an earlier chained user statusLine command if Tew wrapped one.
    public static func extractChainedCommand(from tewStatusLineCommand: String) -> String? {
        let tokens = tewStatusLineCommand.split(separator: " ")
        guard let idx = tokens.firstIndex(of: "--chain"), idx + 1 < tokens.count else {
            return nil
        }
        let b64 = String(tokens[idx + 1])
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func previewInstallUsageBridge(
        for provider: AgentProvider,
        hookExecutablePath: String,
        configURL: URL? = nil
    ) throws -> HookConfigFileChange {
        guard let url = configURL ?? defaultUsageBridgeConfigURL(for: provider) else {
            throw NSError(domain: "TewHookConfig", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "\(provider.displayName) does not use a statusLine usage bridge."
            ])
        }
        let existed = FileManager.default.fileExists(atPath: url.path)
        let original = existed ? (try String(contentsOf: url, encoding: .utf8)) : ""
        let merged = try mergeUsageBridgeJSON(original: original, provider: provider, hookExecutablePath: hookExecutablePath)

        let summary: String
        switch provider {
        case .claudeCode:
            summary = "Configures Claude Code's official statusLine in \(url.path) to forward only numeric 5h & weekly rate_limits to Tew locally (wraps & preserves any existing statusLine)."
        case .antigravity:
            summary = "Configures Antigravity CLI's official statusLine (stack_with_default: true) in \(url.path) to forward only numeric 5h & weekly rate_limits to Tew locally."
        default:
            summary = "Updates \(url.path) for local usage limit tracking."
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

    public static func previewRemoveUsageBridge(
        for provider: AgentProvider,
        configURL: URL? = nil
    ) throws -> HookConfigFileChange {
        guard let url = configURL ?? defaultUsageBridgeConfigURL(for: provider) else {
            throw NSError(domain: "TewHookConfig", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "\(provider.displayName) does not use a statusLine usage bridge."
            ])
        }
        let existed = FileManager.default.fileExists(atPath: url.path)
        let original = existed ? (try String(contentsOf: url, encoding: .utf8)) : ""
        let cleaned = existed ? try removeUsageBridgeFromJSON(original: original) : "{}\n"

        return HookConfigFileChange(
            provider: provider,
            targetURL: url,
            existedBefore: existed,
            originalContent: original,
            proposedContent: cleaned,
            summary: "Removes Tew's statusLine usage bridge from \(url.path) and restores any previous statusLine command."
        )
    }

    public static func mergeUsageBridgeJSON(
        original: String,
        provider: AgentProvider,
        hookExecutablePath: String
    ) throws -> String {
        var root = try parseJSONObject(original)
        var chained: String? = nil

        if let existingSL = root["statusLine"] as? [String: Any],
           let existingCmd = existingSL["command"] as? String {
            if isTewStatusLineCommand(existingCmd) {
                chained = extractChainedCommand(from: existingCmd)
            } else if !existingCmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chained = existingCmd
            }
        }

        let cmd = statusLineCommand(
            hookExecutablePath: hookExecutablePath,
            provider: provider,
            chainedCommand: chained
        )

        var slObj: [String: Any] = [
            "type": "command",
            "command": cmd
        ]
        if provider == .antigravity {
            slObj["enabled"] = true
            slObj["stack_with_default"] = true
        }
        root["statusLine"] = slObj
        return try encodePrettyJSON(root)
    }

    public static func removeUsageBridgeFromJSON(original: String) throws -> String {
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "{}\n"
        }
        var root = try parseJSONObject(original)
        guard let existingSL = root["statusLine"] as? [String: Any],
              let existingCmd = existingSL["command"] as? String,
              isTewStatusLineCommand(existingCmd) else {
            return original
        }

        if let restored = extractChainedCommand(from: existingCmd) {
            var restoredSL = existingSL
            restoredSL["command"] = restored
            root["statusLine"] = restoredSL
        } else {
            root.removeValue(forKey: "statusLine")
        }
        return try encodePrettyJSON(root)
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
        // OpenCode hooks are a standalone plugin file, not a JSON merge.
        let merged = provider == .opencode
            ? opencodePluginSource(hookExecutablePath: hookExecutablePath)
            : try mergeJSON(original: original, provider: provider, hookExecutablePath: hookExecutablePath)

        let summary: String
        switch provider {
        case .claudeCode:
            summary = "Adds non-blocking Tew hooks for UserPromptSubmit, PreToolUse, Notification, Stop, and SessionEnd into \(url.path)."
        case .codex:
            summary = "Adds non-blocking Tew hooks for UserPromptSubmit, PreToolUse, PermissionRequest, Stop, and SessionEnd into \(url.path)."
        case .cursor:
            summary = "Adds non-blocking Tew hooks for beforeSubmitPrompt, beforeShellExecution, afterFileEdit, and stop into \(url.path)."
        case .antigravity:
            summary = "Adds a non-blocking Tew hook group (PreInvocation, PreToolUse, Stop) into \(url.path), preserving your other hook groups. Takes effect from the next Antigravity session."
        case .opencode:
            summary = "Adds the Tew plugin file \(url.path) (auto-loaded by OpenCode). It forwards session busy/idle, chat/tool execution, and permission events to Tew as working / done / needs-you states; it never reads prompts or code. Removal deletes only this file."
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

        if provider == .opencode {
            // Standalone plugin file: removal deletes it (after backup).
            return HookConfigFileChange(
                provider: provider,
                targetURL: url,
                existedBefore: existed,
                originalContent: original,
                proposedContent: "(Tew OpenCode plugin file removed)",
                summary: "Deletes only the Tew OpenCode plugin file \(url.path) (a backup is saved first). Your other OpenCode plugins are untouched.",
                deletesFileOnApply: true
            )
        }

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
        if text.contains(hookMarker) { return true }
        // Fallback for legacy installs without hookMarker: avoid matching a statusLine-only entry
        if provider == .claudeCode,
           let root = try? parseJSONObject(text),
           let hooksObj = root["hooks"],
           let hooksData = try? JSONSerialization.data(withJSONObject: hooksObj),
           let hooksText = String(data: hooksData, encoding: .utf8) {
            return isTewCommand(hooksText)
        }
        return isTewCommand(text) && !isTewStatusLineCommand(text)
    }

    /// Read-only check for which supported AI coding agents appear to be
    /// installed on this Mac (by checking their standard config directories).
    public static func detectAvailableProviders(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [AgentProvider] {
        let fm = FileManager.default
        return AgentProvider.allCases.filter { provider in
            let dir: URL
            switch provider {
            case .claudeCode:
                dir = homeDirectory.appendingPathComponent(".claude", isDirectory: true)
            case .codex:
                dir = homeDirectory.appendingPathComponent(".codex", isDirectory: true)
            case .cursor:
                dir = homeDirectory.appendingPathComponent(".cursor", isDirectory: true)
            case .antigravity:
                dir = homeDirectory.appendingPathComponent(".gemini", isDirectory: true)
            case .opencode:
                let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"]
                let base = (xdg.flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) })
                    ?? homeDirectory.appendingPathComponent(".config", isDirectory: true)
                dir = base.appendingPathComponent("opencode", isDirectory: true)
            }
            return fm.fileExists(atPath: dir.path)
        }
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

        if change.deletesFileOnApply {
            if FileManager.default.fileExists(atPath: change.targetURL.path) {
                try FileManager.default.removeItem(at: change.targetURL)
            }
            return backupURL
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

        case .antigravity:
            // Antigravity's hooks.json maps named hook groups to events.
            // Ours lives under "tew"; PreInvocation/Stop take flat handler
            // lists, PreToolUse takes {matcher, hooks}. Commands print the
            // JSON Antigravity expects on stdout (allow / no-op).
            func flatHandler(_ state: AgentLifecycleState, output: String) -> [String: Any] {
                [
                    "type": "command",
                    "command": shellCommand(hookExecutablePath: hookExecutablePath, provider: provider, state: state, trailingJSONOutput: output),
                ]
            }
            let group: [String: Any] = [
                "enabled": true,
                "PreInvocation": [flatHandler(.working, output: "{}")],
                "PreToolUse": [[
                    "matcher": "",
                    "hooks": [flatHandler(.working, output: "{\"decision\":\"allow\"}")],
                ] as [String: Any]],
                "Stop": [flatHandler(.done, output: "{}")],
            ]
            root["tew"] = group
            return try encodePrettyJSON(root)

        case .opencode:
            throw NSError(domain: "TewHookConfig", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenCode hooks are a plugin file, not JSON — use previewInstall/applyChange."])
        }

        root["hooks"] = hooks
        return try encodePrettyJSON(root)
    }

    public static func removeTewHooksFromJSON(original: String, provider: AgentProvider) throws -> String {
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "{}\n"
        }
        var root = try parseJSONObject(original)

        if provider == .antigravity {
            // Named-group format: removing the "tew" group is the whole job;
            // every other group is preserved untouched.
            root.removeValue(forKey: "tew")
            return try encodePrettyJSON(root)
        }
        if provider == .opencode {
            throw NSError(domain: "TewHookConfig", code: 2, userInfo: [NSLocalizedDescriptionKey: "OpenCode hooks are a plugin file — removal deletes tew.js via previewRemove."])
        }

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

            case .antigravity, .opencode:
                // Handled above (named group / plugin file); unreachable here.
                filtered = entries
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

    // MARK: - OpenCode Plugin Source

    /// Source of the standalone OpenCode plugin file (`tew.js`) installed
    /// into the global plugins directory, which OpenCode auto-loads.
    /// Forwards lifecycle state to TewHook and nothing else — it never
    /// reads prompts, messages, or code. The helper path is embedded as a
    /// JSON string literal; Bun's `$` shell quotes interpolated values.
    public static func opencodePluginSource(hookExecutablePath: String) -> String {
        let pathLiteral = (try? JSONEncoder().encode(hookExecutablePath))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        return """
        // \(hookMarker)
        // Tew (menu bar pet) lifecycle plugin for OpenCode.
        // Forwards session/permission state to the TewHook helper only.
        const TEW_HOOK = \(pathLiteral);

        export const TewPlugin = async ({ $ }) => {
          const notify = async (state, sessionID) => {
            try {
              await $`${TEW_HOOK} opencode ${state} ${String(sessionID ?? "default")}`.quiet().nothrow();
            } catch {}
          };
          const sessionOf = (props) =>
            props?.sessionID ?? props?.info?.sessionID ?? props?.sessionId ?? "default";
          return {
            event: async ({ event }) => {
              const props = event.properties ?? {};
              const sessionID = sessionOf(props);
              switch (event.type) {
                case "session.status":
                  if (props.status?.type === "busy") await notify("working", sessionID);
                  else if (props.status?.type === "idle") await notify("done", sessionID);
                  break;
                case "session.idle":
                  await notify("done", sessionID);
                  break;
                case "session.deleted":
                case "session.error":
                  await notify("idle", sessionID);
                  break;
                case "permission.asked":
                case "permission.updated":
                  await notify("needsYou", sessionID);
                  break;
                case "permission.replied":
                  await notify("working", sessionID);
                  break;
              }
            },
            "chat.message": async (input) => {
              await notify("working", input.sessionID);
            },
            "tool.execute.before": async (input) => {
              await notify(input.tool === "question" ? "needsYou" : "working", input.sessionID);
            },
            "permission.replied": async (input) => {
              await notify("working", input.sessionID);
            },
          };
        };

        export default TewPlugin;
        """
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
