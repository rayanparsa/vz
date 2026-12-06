// Consoles.swift
//
// Console parts. `vz node console` and `vz node logs` use whatever
// part the node's platform chose; they never ask which OS the node runs.

import Foundation
import LabCore
import Virtualization

/// The virtio serial console (hvc0 in Linux). Every attached window sees the
/// output; with `consoleLog: true` it is also written to a file per boot.
@MainActor
public final class VirtioSerialConsole: ConsolePart {
    private let logging: Bool
    private var console: ConsoleMultiplexer?

    public init(logging: Bool) {
        self.logging = logging
    }

    public func install(into machine: MachineAssembly) throws {
        let logFile = logging ? machine.state.consoleLog(startedAt: Date()) : nil
        let console = try ConsoleMultiplexer(node: machine.node.name, logFile: logFile)
        let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
        serial.attachment = VZFileHandleSerialPortAttachment(
            fileHandleForReading: console.toGuest.fileHandleForReading,
            fileHandleForWriting: console.fromGuest.fileHandleForWriting
        )
        machine.serialPorts.append(serial)
        self.console = console
    }

    public var isAvailable: Bool { true }

    public func multiplexer() throws -> ConsoleMultiplexer {
        guard let console else { throw RuntimeError.io("the console is not set up yet") }
        return console
    }

    public func start() { console?.start() }
    public func close() { console?.close() }
}

/// For an OS that does not use vz's serial console. Attaching fails
/// with a hint about what to use instead.
public struct NoConsole: ConsolePart {
    public let hint: String

    public init(hint: String) {
        self.hint = hint
    }

    public var isAvailable: Bool { false }

    public func install(into machine: MachineAssembly) throws {}

    public func multiplexer() throws -> ConsoleMultiplexer {
        throw RuntimeError.io(hint)
    }

    public func start() {}
    public func close() {}
}
