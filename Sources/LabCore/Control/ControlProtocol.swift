// ControlProtocol.swift
//
// Newline-delimited JSON spoken on <state>/control.sock.
// One request, one response, then the connection closes.
// The console operation is the exception: after the response line the
// connection becomes a raw byte pipe to that node's serial console.

import Foundation

public struct ControlRequest: Codable, Sendable, Equatable {
    public var id: String
    public var op: String
    public var nodes: [String]?
    public var force: Bool?
    public var timeout: Int?
    public var link: String?
    public var up: Bool?
    public var node: String?
    public var iface: String?
    public var index: Int?
    public var insert: Bool?
    public var bytes: UInt64?
    public var action: String?
    public var device: String?

    public init(
        op: String,
        nodes: [String]? = nil,
        force: Bool? = nil,
        timeout: Int? = nil,
        link: String? = nil,
        up: Bool? = nil,
        node: String? = nil,
        iface: String? = nil,
        index: Int? = nil,
        insert: Bool? = nil,
        bytes: UInt64? = nil,
        action: String? = nil,
        device: String? = nil
    ) {
        self.id = UUID().uuidString
        self.op = op
        self.nodes = nodes
        self.force = force
        self.timeout = timeout
        self.link = link
        self.up = up
        self.node = node
        self.iface = iface
        self.index = index
        self.insert = insert
        self.bytes = bytes
        self.action = action
        self.device = device
    }
}

public struct InterfaceReport: Codable, Sendable, Equatable {
    public var name: String
    public var mac: String
    public var attach: String?
    public var connected: Bool
    public var reservedIP: String?
    /// Address the guest is actually using, when known.
    public var ip: String?
    /// How `ip` was found: reservation, lease, hostname or reserved.
    public var ipSource: AddressSource?
    /// With a reservation in the lab file: whether macOS's DHCP server holds it now.
    public var reservationActive: Bool?

    public init(
        name: String,
        mac: String,
        attach: String?,
        connected: Bool,
        reservedIP: String?,
        ip: String? = nil,
        ipSource: AddressSource? = nil,
        reservationActive: Bool? = nil
    ) {
        self.name = name
        self.mac = mac
        self.attach = attach
        self.connected = connected
        self.reservedIP = reservedIP
        self.ip = ip
        self.ipSource = ipSource
        self.reservationActive = reservationActive
    }
}

public struct NodeReport: Codable, Sendable, Equatable {
    public var name: String
    public var state: String
    public var cpus: Int
    public var memory: String
    /// Whether `node console` works: false when the platform has no serial console.
    public var console: Bool
    public var interfaces: [InterfaceReport]

    public init(
        name: String,
        state: String,
        cpus: Int,
        memory: String,
        console: Bool = true,
        interfaces: [InterfaceReport]
    ) {
        self.name = name
        self.state = state
        self.cpus = cpus
        self.memory = memory
        self.console = console
        self.interfaces = interfaces
    }
}

public struct ControlResult: Codable, Sendable, Equatable {
    public var ready: Bool?
    public var pid: Int32?
    public var name: String?
    public var file: String?
    public var stateDirectory: String?
    public var nodes: [NodeReport]?
    public var nodeNames: [String]?
    /// How long the command took, for `vz up` and `vz down` with --json.
    public var seconds: Double?

    public init(
        ready: Bool? = nil,
        pid: Int32? = nil,
        name: String? = nil,
        file: String? = nil,
        stateDirectory: String? = nil,
        nodes: [NodeReport]? = nil,
        nodeNames: [String]? = nil
    ) {
        self.ready = ready
        self.pid = pid
        self.name = name
        self.file = file
        self.stateDirectory = stateDirectory
        self.nodes = nodes
        self.nodeNames = nodeNames
    }
}

public struct ControlResponse: Codable, Sendable, Equatable {
    public var id: String
    public var ok: Bool
    public var error: String?
    public var result: ControlResult?

    public init(id: String, ok: Bool, error: String? = nil, result: ControlResult? = nil) {
        self.id = id
        self.ok = ok
        self.error = error
        self.result = result
    }
}

public enum ControlCodec {
    public static func line<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(value)
        data.append(0x0A)
        return data
    }

    public static func decode<T: Decodable>(_ line: Data, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: line)
    }
}

public enum ControlChannelError: Error, CustomStringConvertible, LocalizedError, Equatable {
    case message(String)

    public var description: String {
        switch self {
        case .message(let text): text
        }
    }
    public var errorDescription: String? { description }
}

/// Unix stream socket helpers shared by the lab process and the CLI.
public enum ControlChannel {
    public static func call(socket path: String, request: ControlRequest) throws -> ControlResponse {
        let fd = try connect(path)
        defer { close(fd) }
        try writeAll(fd, ControlCodec.line(request))
        guard let line = readLine(fd) else {
            throw ControlChannelError.message("lab process closed the connection")
        }
        return try ControlCodec.decode(line)
    }

    public static func connect(_ path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw ControlChannelError.message("socket: \(errnoText())")
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let max = MemoryLayout.size(ofValue: address.sun_path) - 1
        guard path.utf8.count < max else {
            close(fd)
            throw ControlChannelError.message("control socket path is too long: \(path)")
        }
        writeSocketPath(path, into: &address)
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let rc = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                Darwin.connect(fd, raw, length)
            }
        }
        guard rc == 0 else {
            let code = errno
            let reason = String(cString: strerror(code))
            close(fd)
            if code == ENOENT || code == ECONNREFUSED {
                throw ControlChannelError.message("lab is not running")
            }
            throw ControlChannelError.message("connect \(path): \(reason)")
        }
        return fd
    }

    public static func listen(path: String) throws -> Int32 {
        if path.utf8.count >= 104 {
            throw ControlChannelError.message(
                "control socket path is too long (\(path.count) bytes). Use a shorter state directory."
            )
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlChannelError.message("socket: \(errnoText())") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        writeSocketPath(path, into: &address)
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                Darwin.bind(fd, raw, length)
            }
        }
        guard bound == 0 else {
            let reason = errnoText()
            close(fd)
            throw ControlChannelError.message("bind \(path): \(reason)")
        }
        chmod(path, 0o600)
        guard Darwin.listen(fd, 16) == 0 else {
            let reason = errnoText()
            close(fd)
            throw ControlChannelError.message("listen \(path): \(reason)")
        }
        return fd
    }

    public static func accept(_ fd: Int32) -> Int32 {
        Darwin.accept(fd, nil, nil)
    }

    @discardableResult
    public static func writeAll(_ fd: Int32, _ data: Data) throws -> Bool {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return true }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(fd, base.advanced(by: sent), raw.count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw ControlChannelError.message("write: \(errnoText())")
                }
                if n == 0 { return false }
                sent += n
            }
            return true
        }
    }

    /// Reads until newline. The newline is not included. nil on EOF.
    public static func readLine(_ fd: Int32, limit: Int = 1_000_000) -> Data? {
        var data = Data()
        var byte: UInt8 = 0
        while data.count < limit {
            let n = Darwin.read(fd, &byte, 1)
            if n == 0 { return data.isEmpty ? nil : data }
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if byte == 0x0A { return data }
            data.append(byte)
        }
        return nil
    }

    static func errnoText() -> String {
        String(cString: strerror(errno))
    }

    /// Copies a path into sun_path. The caller already checked the length.
    private static func writeSocketPath(_ path: String, into address: inout sockaddr_un) {
        let max = MemoryLayout.size(ofValue: address.sun_path)
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: max) { raw in
                _ = path.withCString { strcpy(raw, $0) }
            }
        }
    }
}
