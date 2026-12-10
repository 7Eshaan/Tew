import Darwin
import Foundation
import TewCore

// Ultra-lightweight, zero-blocking lifecycle hook emitter.
// Never reads stdin (never reads prompts or code), never blocks, always exits 0.
func runHook() {
    let args = CommandLine.arguments
    guard args.count >= 3,
          let provider = AgentProvider(rawValue: args[1]),
          let state = AgentLifecycleState(rawValue: args[2]) else {
        return
    }

    let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSTemporaryDirectory())
    let sockPath = appSupport.appendingPathComponent("Tew/agent.sock").path

    guard FileManager.default.fileExists(atPath: sockPath) else {
        return
    }

    let ppid = getppid()
    let sessionEnv = ProcessInfo.processInfo.environment["CLAUDE_SESSION_ID"]
        ?? ProcessInfo.processInfo.environment["CODEX_THREAD_ID"]
        ?? ProcessInfo.processInfo.environment["TERM_SESSION_ID"]
    let sessionKey = sessionEnv.map { String($0.prefix(32)) } ?? "pid-\(ppid)"

    let packet = AgentHookPacket(
        provider: provider,
        state: state,
        sessionKey: sessionKey,
        pid: ppid,
        timestamp: Date().timeIntervalSince1970
    )

    guard let data = try? JSONEncoder().encode(packet), data.count < 1024 else {
        return
    }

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

runHook()
