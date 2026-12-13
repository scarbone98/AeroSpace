import Darwin
import Foundation

/// The CLI has one connection and no other work while waiting for the server.
/// Blocking I/O avoids starting Network.framework and dispatching each read and write.
package struct BlockingSocketClient {
    private let handle: FileHandle

    package init(path: String) throws {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let bytes = path.utf8
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            unsafe buffer.copyBytes(from: bytes)
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw socketError() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var enabled: Int32 = 1
        guard unsafe setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else { throw socketError() }
        let status = withUnsafePointer(to: &address) { ptr in
            unsafe ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                unsafe connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard status == 0 else { throw socketError() }
        try self.init(handle: handle)
    }

    package init(handle: FileHandle) throws {
        self.handle = handle
        try handle.write(contentsOf: withUnsafeBytes(of: SOCKET_PROTOCOL_VERSION) { unsafe Data($0) })
        let version = try readUInt32()
        if version != SOCKET_PROTOCOL_VERSION { throw SocketVersionMismatch(serverVersion: version) }
    }

    package func write(_ request: ClientRequest) throws {
        try handle.write(contentsOf: encodeSocketMessage(request, JSONEncoder()))
    }

    package func readMessage() throws -> Data {
        try readExactly(Int(readUInt32()))
    }

    private func readUInt32() throws -> UInt32 {
        let bytes = try readExactly(4)
        return unsafe bytes.withUnsafeBytes { unsafe $0.loadUnaligned(as: UInt32.self) }
    }

    private func readExactly(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            // Bound each allocation even when the peer sends a bogus length.
            guard let chunk = try handle.read(upToCount: min(count - data.count, 64 * 1024)), !chunk.isEmpty else {
                throw POSIXError(.ECONNRESET)
            }
            data.append(chunk)
        }
        return data
    }
}

private func socketError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
}
