// RuntimeChanges.swift
//
// Changes to a running lab: `vz link`, `vz port`, `vz media`,
// `vz usb` and `vz node memory`. Each one is a request to the lab
// process over its control socket.

import ArgumentParser
import Foundation
import LabCore

// MARK: link

struct LinkCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "link",
        abstract: "Plug or unplug both ends of a cable.",
        subcommands: [LinkUp.self, LinkDown.self]
    )

    static func set(_ global: GlobalOptions, link: String, up: Bool) throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "link", link: link, up: up))
        if global.json {
            try Output.json(result)
        } else {
            Term.success(
                "Link \(link.bold) is \(Term.plug(up))",
                detail: ["both ends \(up ? "plugged in" : "unplugged")"]
            )
        }
    }
}

struct LinkUp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "up", abstract: "Plug both ends of a cable.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Link name.", completion: .links) var link: String

    func run() async throws { try LinkCommand.set(global, link: link, up: true) }
}

struct LinkDown: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "down", abstract: "Unplug both ends of a cable.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Link name.", completion: .links) var link: String

    func run() async throws { try LinkCommand.set(global, link: link, up: false) }
}

// MARK: port

struct PortCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "port",
        abstract: "Plug or unplug one NIC (switch or link).",
        subcommands: [PortUp.self, PortDown.self]
    )

    static func set(_ global: GlobalOptions, port: String, up: Bool) throws {
        let parts = port.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            throw global.fail("'\(port)' is not <node>/<interface>")
        }
        let loaded = try global.loadLab()
        let result = try global.control(
            loaded,
            ControlRequest(op: "port", up: up, node: parts[0], iface: parts[1])
        )
        if global.json { try Output.json(result) } else { Term.success("Port \(port.bold) is \(Term.plug(up))") }
    }
}

struct PortUp: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "up", abstract: "Plug one NIC.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "<node>/<interface>", completion: .ports) var port: String

    func run() async throws { try PortCommand.set(global, port: port, up: true) }
}

struct PortDown: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "down", abstract: "Unplug one NIC.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "<node>/<interface>", completion: .ports) var port: String

    func run() async throws { try PortCommand.set(global, port: port, up: false) }
}

// MARK: media

struct MediaCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "media",
        abstract: "Eject or insert a USB disk.",
        subcommands: [MediaEject.self, MediaInsert.self]
    )

    static func set(_ global: GlobalOptions, disk: String, insert: Bool) throws {
        let parts = disk.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let index = Int(parts[1]) else {
            throw global.fail("'\(disk)' is not <node>/<disk index>")
        }
        let loaded = try global.loadLab()
        let result = try global.control(
            loaded,
            ControlRequest(op: "media", node: parts[0], index: index, insert: insert)
        )
        if global.json {
            try Output.json(result)
        } else {
            Term.success("Disk \(disk.bold) \(insert ? "inserted".green : "ejected".yellow)")
        }
    }
}

struct MediaEject: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "eject", abstract: "Detach a USB disk.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "<node>/<disk index>") var disk: String

    func run() async throws { try MediaCommand.set(global, disk: disk, insert: false) }
}

struct MediaInsert: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "insert", abstract: "Attach a USB disk again.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "<node>/<disk index>") var disk: String

    func run() async throws { try MediaCommand.set(global, disk: disk, insert: true) }
}

// MARK: usb

struct USBCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "usb",
        abstract: "Attach or detach a host USB device.",
        subcommands: [USBAttach.self, USBDetach.self]
    )

    static func set(_ global: GlobalOptions, node: String, device: String, attach: Bool) throws {
        guard USBDevice(parsing: device) != nil else {
            throw global.fail("'\(device)' is not a USB id, expected e.g. 0403:6001")
        }
        let loaded = try global.loadLab()
        let action = attach ? "attach" : "detach"
        let result = try global.control(
            loaded,
            ControlRequest(op: "usb", node: node, action: action, device: device)
        )
        if global.json {
            try Output.json(result)
        } else {
            Term.success(
                "\(attach ? "Attached" : "Detached") USB device \(device.bold) \(attach ? "to" : "from") \(node.bold)"
            )
        }
    }
}

struct USBAttach: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "attach",
        abstract: "Attach a host USB device to a node."
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String
    @Argument(help: "<vendorId>:<productId>, e.g. 0403:6001") var device: String

    func run() async throws { try USBCommand.set(global, node: node, device: device, attach: true) }
}

struct USBDetach: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "detach",
        abstract: "Detach a host USB device from a node."
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String
    @Argument(help: "<vendorId>:<productId>, e.g. 0403:6001") var device: String

    func run() async throws { try USBCommand.set(global, node: node, device: device, attach: false) }
}

// MARK: node memory

struct Memory: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Set a node's memory balloon target.")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.", completion: .nodes) var node: String
    @Argument(help: "Target size, e.g. 512MiB.") var size: String

    func run() async throws {
        guard let bytes = ByteSize(parsing: size) else {
            throw global.fail("'\(size)' is not a size; use a number with B, KiB, MiB, GiB or TiB, e.g. 512MiB")
        }
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "memory", node: node, bytes: bytes.bytes))
        if global.json {
            try Output.json(result)
        } else {
            Term.success("Memory target of \(node.bold) is \(bytes.description.bold)")
        }
    }
}
