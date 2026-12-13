import Darwin
import Foundation
import TewCore

/// Listens on a non-blocking Unix domain datagram socket (`~/Library/Application Support/Tew/agent.sock`)
/// for instant agent lifecycle hook events and local statusLine usage snapshots with zero polling overhead.
@MainActor
final class AgentSocketServer {
    private var socketFD: Int32 = -1
    private var readSource: DispatchSourceRead?
    private let socketQueue = DispatchQueue(label: "com.tew.agentsock", qos: .utility)
    private var socketPath: String?

    var onPacket: ((AgentHookPacket) -> Void)?
    var onUsagePacket: ((AgentUsagePacket) -> Void)?

    func start() {
        guard socketFD < 0 else { return }

        let dir = TewStorage.appSupportDirectory()
        let path = dir.appendingPathComponent("agent.sock").path
        unlink(path)

        let fd = socket(AF_UNIX, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else {
            close(fd)
            return
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawPtr in
            for (i, b) in bytes.enumerated() {
                rawPtr[i] = UInt8(bitPattern: b)
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                bind(fd, saPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            return
        }

        socketFD = fd
        socketPath = path

        let source = Self.makeSource(
            fd: fd,
            queue: socketQueue,
            onHookPacket: { [weak self] packet in
                Task { @MainActor [weak self] in
                    self?.onPacket?(packet)
                }
            },
            onUsagePacket: { [weak self] packet in
                Task { @MainActor [weak self] in
                    self?.onUsagePacket?(packet)
                }
            }
        )
        readSource = source
        source.resume()
    }

    func stop() {
        if let source = readSource {
            source.cancel()
            readSource = nil
        } else if socketFD >= 0 {
            close(socketFD)
        }
        socketFD = -1
        if let path = socketPath {
            unlink(path)
            socketPath = nil
        }
    }

    private nonisolated static func makeSource(
        fd: Int32,
        queue: DispatchQueue,
        onHookPacket: @escaping @Sendable (AgentHookPacket) -> Void,
        onUsagePacket: @escaping @Sendable (AgentUsagePacket) -> Void
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 2048)
            let decoder = JSONDecoder()
            while true {
                let n = recv(fd, &buffer, buffer.count, 0)
                if n <= 0 { break }
                let data = Data(buffer[0..<n])
                if let usage = try? decoder.decode(AgentUsagePacket.self, from: data), usage.kind == "usage" {
                    onUsagePacket(usage)
                } else if let packet = try? decoder.decode(AgentHookPacket.self, from: data) {
                    onHookPacket(packet)
                }
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        return source
    }
}
