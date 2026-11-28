import Foundation

/// Talks to bankshotd over its private Unix socket: one JSON request line,
/// one JSON response line, one connection per request, as the CLI does.
struct DaemonClient {
    let socketPath: String

    enum Failure: Error, LocalizedError {
        case unreachable(String)
        case daemon(String)
        case garbled

        var errorDescription: String? {
            switch self {
            case .unreachable(let why): return why
            case .daemon(let why): return why
            case .garbled: return "bankshotd sent something unreadable"
            }
        }
    }

    private struct Request: Encodable {
        let id: String
        let type: String
        let payload: Payload
        struct Payload: Encodable { let limit: Int }
    }

    private struct Response: Decodable {
        let success: Bool
        let error: String?
        let data: ActivityData?
        struct ActivityData: Decodable { let entries: [Entry]? }
    }

    /// Every entry the daemon remembers, oldest first.
    func activity() throws -> [Entry] {
        let req = Request(id: "menubar-" + UUID().uuidString, type: "activity", payload: .init(limit: 0))
        var line = try JSONEncoder().encode(req)
        line.append(0x0A)
        let reply = try roundTrip(line)
        guard let resp = try? JSONDecoder().decode(Response.self, from: reply) else { throw Failure.garbled }
        guard resp.success else { throw Failure.daemon(resp.error ?? "bankshotd refused the request") }
        return resp.data?.entries ?? []
    }

    private func roundTrip(_ request: Data) throws -> Data {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.unreachable("couldn't open a socket") }
        defer { close(fd) }

        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = Array(socketPath.utf8CString)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.count <= capacity else { throw Failure.unreachable("socket path is too long") }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            path.withUnsafeBytes { buf.copyMemory(from: $0) }
        }
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else {
            throw Failure.unreachable("bankshotd isn't answering on \(socketPath)")
        }

        try request.withUnsafeBytes { raw in
            var sent = 0
            while sent < raw.count {
                let n = write(fd, raw.baseAddress! + sent, raw.count - sent)
                guard n > 0 else { throw Failure.unreachable("bankshotd hung up") }
                sent += n
            }
        }

        var reply = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n < 0 { throw Failure.unreachable("bankshotd stopped mid-reply") }
            if n == 0 { break }
            reply.append(contentsOf: chunk[0..<n])
            if chunk[n - 1] == 0x0A { break }
        }
        return reply
    }
}
