// ControlServer.swift
//
// Unix socket in the state directory. CLI commands send one JSON line and
// read one JSON line. `console` switches that connection to a raw pipe
// after the response: guest output out, keystrokes in, close to detach.

import Darwin
import Foundation
import LabCore

@MainActor
public final class ControlServer {
    private let runner: LabRunner
    private var listenFD: Int32 = -1
    private var stopped = false

    public init(runner: LabRunner) {
        self.runner = runner
    }

    public func start() throws {
        let path = runner.loaded.stateDirectory.controlSocket.path
        listenFD = try ControlChannel.listen(path: path)
        runner.onIdle = { [weak self] in
            self?.stop()
        }
    }

    public func stop() {
        stopped = true
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
    }

    public func serve() async {
        while !stopped {
            let listen = listenFD
            if listen < 0 { break }
            let client = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                DispatchQueue.global().async {
                    continuation.resume(returning: ControlChannel.accept(listen))
                }
            }
            if client < 0 { break }
            Task { await self.handle(client) }
        }
    }

    private func handle(_ fd: Int32) async {
        let line = await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
            DispatchQueue.global().async {
                continuation.resume(returning: ControlChannel.readLine(fd))
            }
        }
        guard let line else {
            close(fd)
            return
        }
        // readLine is blocking. Hop it off the main actor.
        let request: ControlRequest
        do {
            request = try ControlCodec.decode(line)
        } catch {
            write(fd, ControlResponse(id: "", ok: false, error: "malformed request"))
            close(fd)
            return
        }
        if request.op == "console" {
            await console(fd, request)
            return
        }
        do {
            let result = try await runner.perform(request)
            write(fd, ControlResponse(id: request.id, ok: true, result: result))
            if request.op == "down" && !runner.isRunning {
                stop()
            }
        } catch {
            write(fd, ControlResponse(id: request.id, ok: false, error: runtimeMessage(error)))
        }
        close(fd)
    }

    /// Switches the connection to a raw pipe to the node's serial console.
    /// The attachment owns the socket from here on; only the reader below
    /// closes it, after it has been detached.
    private func console(_ fd: Int32, _ request: ControlRequest) async {
        let node = request.node ?? ""
        let console: ConsoleMultiplexer
        let info: ControlResult
        do {
            info = try runner.consoleInfo(node: node)
            console = try runner.console(for: node)
        } catch {
            write(fd, ControlResponse(id: request.id, ok: false, error: runtimeMessage(error)))
            close(fd)
            return
        }
        let attachment = ConsoleAttachment(fd: fd)
        guard let line = try? ControlCodec.line(ControlResponse(id: request.id, ok: true, result: info)),
            attachment.write(line)
        else {
            attachment.close()
            return
        }
        console.attach(attachment)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                var buffer = [UInt8](repeating: 0, count: 4096)
                while true {
                    let n = Darwin.read(fd, &buffer, buffer.count)
                    if n < 0 && errno == EINTR { continue }
                    if n <= 0 { break }
                    console.send(Data(buffer.prefix(n)))
                }
                continuation.resume()
            }
        }
        console.detach(attachment)
        attachment.close()
    }

    /// One response line on a plain request connection (not a console).
    private func write(_ fd: Int32, _ response: ControlResponse) {
        guard let data = try? ControlCodec.line(response) else { return }
        _ = try? ControlChannel.writeAll(fd, data)
    }
}
