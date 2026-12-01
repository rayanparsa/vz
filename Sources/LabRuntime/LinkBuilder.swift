// LinkBuilder.swift
//
// Link -> socketpair. Each end goes to one NIC through
// VZFileHandleNetworkDeviceAttachment. Frames move between the two VMs
// inside the kernel; no vz code runs in the data path.

import Foundation
import LabCore

struct Cable {
    let ends: (FileHandle, FileHandle)
    let mtu: Int
}

enum LinkBuilder {
    /// Default socket buffer when the link does not set one.
    static let defaultBuffer = ByteSize.mebibytes(4)

    static func makeCable(name: String, _ link: Link) throws -> Cable {
        var fds: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &fds) == 0 else {
            throw RuntimeError.io("link '\(name)': socketpair failed: \(String(cString: strerror(errno)))")
        }

        // Apple recommends a receive buffer at least twice the send buffer.
        let buffer = Int32(clamping: (link.buffer ?? defaultBuffer).bytes)
        for fd in fds {
            var send = buffer
            var receive = buffer &* 2
            setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &send, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &receive, socklen_t(MemoryLayout<Int32>.size))
        }

        return Cable(
            ends: (
                FileHandle(fileDescriptor: fds[0], closeOnDealloc: true),
                FileHandle(fileDescriptor: fds[1], closeOnDealloc: true)
            ),
            mtu: link.mtu
        )
    }
}
