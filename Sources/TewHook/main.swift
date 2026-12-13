import Darwin
import Foundation
import TewCore

// Ultra-lightweight, zero-blocking lifecycle & statusLine telemetry emitter.
// - Lifecycle mode (`TewHook <provider> <state> [sessionKey]`): ignores stdin completely.
// - StatusLine mode (`TewHook --statusline <provider> [--chain <base64>]`):
//   parses ONLY numeric `rate_limits` fields from stdin (never stores prompts or code),
//   forwards them locally over `agent.sock`, and transparently chains any pre-existing user statusLine.
// Always exits 0.

private func sendDatagram(_ data: Data) {
    guard data.count < 1536 else { return }

    let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSTemporaryDirectory())
    let sockPath = appSupport.appendingPathComponent("Tew/agent.sock").path

    guard FileManager.default.fileExists(atPath: sockPath) else { return }

    let fd = socket(AF_UNIX, SOCK_DGRAM, 0)
    guard fd >= 0 else { return }
    defer { close(fd) }

    _ = fcntl(fd, F_SETFL, O_NONBLOCK)

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = sockPath.utf8CString
    guard pathBytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { return }

    withUnsafeMutableBytes(of: &addr.sun_path) { rawPtr in
        for (i, byte) in pathBytes.enumerated() {
            rawPtr[i] = UInt8(bitPattern: byte)
        }
    }

    let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
    _ = data.withUnsafeBytes { bufPtr in
        withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                sendto(fd, bufPtr.baseAddress, data.count, 0, saPtr, addrLen)
            }
        }
    }
}

private func readBoundedStdin(maxBytes: Int = 256 * 1024) -> Data {
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while result.count < maxBytes {
        let toRead = min(buffer.count, maxBytes - result.count)
        let n = Darwin.read(STDIN_FILENO, &buffer, toRead)
        if n <= 0 { break }
        result.append(contentsOf: buffer[0..<n])
    }
    return result
}

private func runStatusLine(args: [String]) {
    guard args.count >= 3, let provider = AgentProvider(rawValue: args[2]) else {
        return
    }

    let stdinData = readBoundedStdin()
    let now = Date().timeIntervalSince1970

    if !stdinData.isEmpty,
       let snap = AgentUsageParser.parseStatusLineJSON(stdinData, provider: provider, now: now, source: .statusLine) {
        let packet = AgentUsagePacket(
            provider: provider,
            fiveHourUsedPercent: snap.fiveHour?.usedPercent,
            fiveHourResetsAt: snap.fiveHour?.resetsAt,
            weeklyUsedPercent: snap.weekly?.usedPercent,
            weeklyResetsAt: snap.weekly?.resetsAt,
            timestamp: now,
            source: .statusLine
        )
        if let encoded = try? JSONEncoder().encode(packet) {
            sendDatagram(encoded)
        }
    }

    // If Tew wrapped a pre-existing user statusLine command, forward the exact stdin
    // to it and let its stdout flow straight through untouched.
    if let chainIdx = args.firstIndex(of: "--chain"), chainIdx + 1 < args.count,
       let cmdData = Data(base64Encoded: args[chainIdx + 1]),
       let originalCommand = String(data: cmdData, encoding: .utf8),
       !originalCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", originalCommand]
        let pipe = Pipe()
        proc.standardInput = pipe
        proc.standardOutput = FileHandle.standardOutput
        proc.standardError = FileHandle.standardError
        do {
            try proc.run()
            pipe.fileHandleForWriting.write(stdinData)
            try? pipe.fileHandleForWriting.close()
            proc.waitUntilExit()
        } catch {
            // Never fail the host CLI status line
        }
    }
}

private func runLifecycleHook(args: [String]) {
    guard args.count >= 3,
          let provider = AgentProvider(rawValue: args[1]),
          let state = AgentLifecycleState(rawValue: args[2]) else {
        return
    }

    let ppid = getppid()
    let argSession = args.count >= 4 ? String(args[3].prefix(48)) : ""
    let isValidArgSession = !argSession.isEmpty && argSession.allSatisfy {
        $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "."
    }
    let sessionEnv = isValidArgSession ? argSession : nil
    let envSession = ProcessInfo.processInfo.environment["CLAUDE_SESSION_ID"]
        ?? ProcessInfo.processInfo.environment["CODEX_THREAD_ID"]
        ?? ProcessInfo.processInfo.environment["TERM_SESSION_ID"]
        ?? ProcessInfo.processInfo.environment["ANTIGRAVITY_CONVERSATION_ID"]
    let sessionKey = sessionEnv ?? envSession.map { String($0.prefix(32)) } ?? "pid-\(ppid)"

    let packet = AgentHookPacket(
        provider: provider,
        state: state,
        sessionKey: sessionKey,
        pid: ppid,
        timestamp: Date().timeIntervalSince1970
    )

    if let data = try? JSONEncoder().encode(packet) {
        sendDatagram(data)
    }
}

func runMain() {
    let args = CommandLine.arguments
    if args.count >= 2 && args[1] == "--statusline" {
        runStatusLine(args: args)
    } else {
        runLifecycleHook(args: args)
    }
}

runMain()
