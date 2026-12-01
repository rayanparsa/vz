// ConsoleMultiplexer.swift
//
// One serial console per node. The guest's output goes to:
//   - a timestamped log file, when consoleLog is true
//   - a recent-output buffer, replayed when someone attaches
//   - every attached client (`vz node console`, one per window)
// Input from any attached client is written to the guest.

import Darwin
import Foundation
import LabCore
import Synchronization

/// One client connection to a console. It owns the socket: writes and the
/// final close happen under one lock, so a write can never reach a closed
/// descriptor or a new connection that was given the same number.
public final class ConsoleAttachment: Sendable {
    /// A client that cannot take output for this long is dropped, so one
    /// stuck client cannot stall the console for the others.
    static let sendTimeout = timeval(tv_sec: 2, tv_usec: 0)

    private struct State {
        var fd: Int32
        var broken = false
    }

    private let state: Mutex<State>

    public init(fd: Int32) {
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
        var timeout = Self.sendTimeout
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        state = Mutex(State(fd: fd))
    }

    /// Writes all of `data`. On failure the connection is shut down, which
    /// also ends the reader, and later writes are skipped.
    @discardableResult
    public func write(_ data: Data) -> Bool {
        state.withLock { state in
            guard state.fd >= 0, !state.broken else { return false }
            let ok = writeAll(state.fd, data)
            if !ok {
                state.broken = true
                Darwin.shutdown(state.fd, SHUT_RDWR)
            }
            return ok
        }
    }

    /// Closes the socket. Called once, by the thread that reads from it.
    public func close() {
        state.withLock { state in
            guard state.fd >= 0 else { return }
            Darwin.close(state.fd)
            state.fd = -1
        }
    }

    private func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(fd, base + sent, raw.count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                if n == 0 { return false }
                sent += n
            }
            return true
        }
    }
}

public final class ConsoleMultiplexer: @unchecked Sendable {
    // @unchecked: the stored properties are a Mutex and two Pipes, which
    // Foundation does not mark Sendable. The pipes are only used through
    // their file handles, which are thread-safe.

    /// Bytes kept for replay on attach, so the login prompt is visible.
    static let replayLimit = 64 * 1024

    public let node: String
    /// Host writes, guest reads.
    let toGuest = Pipe()
    /// Guest writes, host reads.
    let fromGuest = Pipe()

    private struct State {
        var log: FileHandle?
        var recent = Data()
        var attachments: [ObjectIdentifier: ConsoleAttachment] = [:]
    }

    private let state = Mutex(State())
    /// Serializes keystrokes from several clients into the guest pipe.
    private let input = Mutex(())

    init(node: String, logFile: URL?) throws {
        self.node = node
        if let logFile {
            FileManager.default.createFile(atPath: logFile.path, contents: nil)
            let handle = try FileHandle(forWritingTo: logFile)
            state.withLock { $0.log = handle }
        }
    }

    /// Starts reading guest output. Call once, after the VM is created.
    func start() {
        fromGuest.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.deliver(data)
        }
    }

    private func deliver(_ data: Data) {
        let targets = state.withLock { state -> [ConsoleAttachment] in
            try? state.log?.write(contentsOf: data)
            state.recent.append(data)
            if state.recent.count > Self.replayLimit {
                state.recent = state.recent.suffix(Self.replayLimit)
            }
            return Array(state.attachments.values)
        }
        for attachment in targets {
            attachment.write(data)
        }
    }

    /// Adds a client and replays recent output to it. The replay is written
    /// while holding the lock: output that arrives meanwhile waits for it, so
    /// the client never sees new bytes before old ones. (Lock order is always
    /// console state, then attachment.)
    public func attach(_ attachment: ConsoleAttachment) {
        state.withLock { state in
            state.attachments[ObjectIdentifier(attachment)] = attachment
            // Display only: terminal queries from earlier output would make
            // this client's terminal answer, and the answer would reach the
            // guest as typed input (see ConsoleReplay).
            let replay = ConsoleReplay.removingQueries(state.recent)
            if !replay.isEmpty {
                attachment.write(replay)
            }
        }
    }

    public func detach(_ attachment: ConsoleAttachment) {
        _ = state.withLock { $0.attachments.removeValue(forKey: ObjectIdentifier(attachment)) }
    }

    /// Number of clients attached right now.
    public var attachedCount: Int {
        state.withLock { $0.attachments.count }
    }

    /// Sends keystrokes to the guest.
    public func send(_ data: Data) {
        input.withLock { _ in
            try? toGuest.fileHandleForWriting.write(contentsOf: data)
        }
    }

    /// Stops reading the guest and ends every attached client.
    func close() {
        fromGuest.fileHandleForReading.readabilityHandler = nil
        let attached = state.withLock { state -> [ConsoleAttachment] in
            try? state.log?.close()
            state.log = nil
            let attached = Array(state.attachments.values)
            state.attachments.removeAll()
            return attached
        }
        // Shutting down ends each client's reader, which then closes the socket.
        for attachment in attached {
            attachment.shutdown()
        }
    }
}

extension ConsoleAttachment {
    /// Ends the connection without closing the descriptor; the reader closes it.
    func shutdown() {
        state.withLock { state in
            guard state.fd >= 0 else { return }
            state.broken = true
            Darwin.shutdown(state.fd, SHUT_RDWR)
        }
    }
}
