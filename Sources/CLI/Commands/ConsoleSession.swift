// ConsoleSession.swift
//
// The terminal side of `vz node console`: a raw terminal attached to one
// node's serial console. It runs in the new Terminal window (`vz
// __console`, see ConsoleWindow). Every key goes to the guest; closing the
// window detaches and the VM keeps running.

import Darwin
import Foundation
import LabCore

@MainActor
final class ConsoleSession {
    private let loaded: LoadedLab
    private let node: String
    private var terminal: RawTerminal?
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?
    private var waiter: CheckedContinuation<Void, Never>?
    private var finished = false

    init(loaded: LoadedLab, node: String) {
        self.loaded = loaded
        self.node = node
    }

    func run() async throws {
        fd = try openConsole()
        terminal = RawTerminal()
        defer {
            FileHandle.standardInput.readabilityHandler = nil
            source?.cancel()
            source = nil
            if fd >= 0 {
                close(fd)
                fd = -1
            }
            terminal?.restore()
            terminal = nil
        }
        setTitle()
        status("console: \(node). Close this window to detach; the VM keeps running.")
        startOutput()
        startKeyboard()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if finished {
                continuation.resume()
            } else {
                waiter = continuation
            }
        }
    }

    private func openConsole() throws -> Int32 {
        let request = ControlRequest(op: "console", node: node)
        let fd = try ControlChannel.connect(loaded.stateDirectory.controlSocket.path)
        do {
            try ControlChannel.writeAll(fd, ControlCodec.line(request))
        } catch {
            close(fd)
            throw error
        }
        guard let line = ControlChannel.readLine(fd) else {
            close(fd)
            throw CommandFailure(message: "lab process closed the console connection")
        }
        let response = try ControlCodec.decode(line, as: ControlResponse.self)
        guard response.ok else {
            close(fd)
            throw CommandFailure(message: response.error ?? "cannot attach to \(node)")
        }
        return fd
    }

    private func startOutput() {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.readGuest() }
        }
        source.resume()
        self.source = source
    }

    private func readGuest() {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = Darwin.read(fd, &buffer, buffer.count)
        if count <= 0 {
            if !finished {
                status("console closed: the lab stopped or the node is not running")
                finish()
            }
            return
        }
        try? FileHandle.standardOutput.write(contentsOf: Data(buffer.prefix(count)))
    }

    /// Every byte typed goes to the guest unchanged. Written from the
    /// handler's own thread, in order: hopping each chunk through a Task
    /// would not guarantee the order of a fast paste.
    private func startKeyboard() {
        let socket = fd
        FileHandle.standardInput.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                Task { @MainActor in self?.finish() }
                return
            }
            _ = try? ControlChannel.writeAll(socket, data)
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        FileHandle.standardInput.readabilityHandler = nil
        if fd >= 0 { shutdown(fd, SHUT_RDWR) }
        waiter?.resume()
        waiter = nil
    }

    /// Terminal window and tab title: node and lab name.
    private func setTitle() {
        guard isatty(STDOUT_FILENO) == 1 else { return }
        let title = "\(node) - \(loaded.lab.name) console"
        FileHandle.standardOutput.write(Data("\u{1B}]0;\(title)\u{07}".utf8))
    }

    private func status(_ message: String) {
        let newline = terminal == nil ? "\n" : "\r\n"
        // Dim, so it stands apart from the guest's own output.
        let text = "[\(Product.name)] \(message)"
        let shown = TermStream.err.colors ? text.dim : text
        FileHandle.standardError.write(Data("\(shown)\(newline)".utf8))
    }
}

/// Puts the terminal in raw mode so every key goes to the guest.
/// Does nothing when stdin is not a terminal.
final class RawTerminal {
    private var original = termios()
    private var active = false

    init() {
        guard isatty(STDIN_FILENO) == 1, tcgetattr(STDIN_FILENO, &original) == 0 else { return }
        var raw = original
        cfmakeraw(&raw)
        if tcsetattr(STDIN_FILENO, TCSANOW, &raw) == 0 {
            active = true
        }
    }

    func restore() {
        guard active else { return }
        var original = self.original
        tcsetattr(STDIN_FILENO, TCSANOW, &original)
        active = false
    }

    deinit { restore() }
}
