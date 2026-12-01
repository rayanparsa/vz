// LocalForwarder.swift
//
// vmnet NAT port forwarding is not reachable on the loopback interface.
// For each TCP rule, listen on 127.0.0.1 and ::1 and connect to the guest.
// This is not on the path between VMs. UDP rules stay with vmnet.

import Darwin
import Foundation

final class LocalForwarder: @unchecked Sendable {
    struct Rule: Sendable {
        let hostPort: UInt16
        let guest: String
        let guestPort: UInt16
        let family: Int32
    }

    private let lock = NSLock()
    private var listenFDs: [Int32] = []
    private let log: @Sendable (String) -> Void

    init(log: @escaping @Sendable (String) -> Void) {
        self.log = log
    }

    func start(_ rules: [Rule]) {
        for rule in rules {
            listen(family: AF_INET, port: rule.hostPort, rule: rule)
            listen(family: AF_INET6, port: rule.hostPort, rule: rule)
        }
    }

    func stop() {
        lock.lock()
        let open = listenFDs
        listenFDs.removeAll()
        lock.unlock()
        for fd in open { close(fd) }
    }

    private func listen(family: Int32, port: UInt16, rule: Rule) {
        let fd = socket(family, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        if family == AF_INET6 {
            var only: Int32 = 1
            setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &only, socklen_t(MemoryLayout<Int32>.size))
        }
        let bound = bindLoopback(fd, family: family, port: port)
        let host = family == AF_INET ? "127.0.0.1" : "::1"
        guard bound == 0, Darwin.listen(fd, 16) == 0 else {
            let code = errno
            close(fd)
            if code == EADDRINUSE {
                log("localhost:\(port) (\(host)) is already in use; leaving that address to vmnet")
            }
            return
        }
        lock.lock()
        listenFDs.append(fd)
        lock.unlock()
        log("forwarding \(host):\(port) -> \(rule.guest):\(rule.guestPort)")
        Thread.detachNewThread { [weak self] in
            self?.acceptLoop(fd, rule)
        }
    }

    private func bindLoopback(_ fd: Int32, family: Int32, port: UInt16) -> Int32 {
        if family == AF_INET {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            return withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        var address = sockaddr_in6()
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_port = port.bigEndian
        address.sin6_addr = in6addr_loopback
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
    }

    private func acceptLoop(_ listenFD: Int32, _ rule: Rule) {
        while true {
            let client = accept(listenFD, nil, nil)
            if client < 0 { return }
            let guest = connectGuest(rule)
            if guest < 0 {
                close(client)
                continue
            }
            splice(client, guest)
        }
    }

    private func connectGuest(_ rule: Rule) -> Int32 {
        let fd = socket(rule.family, SOCK_STREAM, 0)
        guard fd >= 0 else { return -1 }
        let rc: Int32
        if rule.family == AF_INET {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = rule.guestPort.bigEndian
            guard inet_pton(AF_INET, rule.guest, &address.sin_addr) == 1 else {
                close(fd)
                return -1
            }
            rc = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        } else {
            var address = sockaddr_in6()
            address.sin6_family = sa_family_t(AF_INET6)
            address.sin6_port = rule.guestPort.bigEndian
            guard inet_pton(AF_INET6, rule.guest, &address.sin6_addr) == 1 else {
                close(fd)
                return -1
            }
            rc = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
                }
            }
        }
        if rc != 0 {
            close(fd)
            return -1
        }
        return fd
    }

    private func splice(_ client: Int32, _ guest: Int32) {
        let pair = FDPair(client, guest)
        pump(from: client, to: guest, pair: pair)
        pump(from: guest, to: client, pair: pair)
    }

    private func pump(from: Int32, to: Int32, pair: FDPair) {
        Thread.detachNewThread {
            var buffer = [UInt8](repeating: 0, count: 65_536)
            var open = true
            while open {
                let n = read(from, &buffer, buffer.count)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { break }
                var sent = 0
                while sent < n {
                    let wrote = buffer.withUnsafeBytes { raw -> Int in
                        guard let base = raw.baseAddress else { return -1 }
                        return write(to, base.advanced(by: sent), n - sent)
                    }
                    if wrote < 0 && errno == EINTR { continue }
                    if wrote <= 0 {
                        // The other side is gone (EPIPE, reset): stop this direction.
                        open = false
                        break
                    }
                    sent += wrote
                }
            }
            shutdown(to, SHUT_WR)
            pair.finished()
        }
    }
}

private final class FDPair: @unchecked Sendable {
    let left: Int32
    let right: Int32
    private let lock = NSLock()
    private var done = 0

    init(_ left: Int32, _ right: Int32) {
        self.left = left
        self.right = right
    }

    func finished() {
        lock.lock()
        done += 1
        let last = done == 2
        lock.unlock()
        if last {
            close(left)
            close(right)
        }
    }
}
