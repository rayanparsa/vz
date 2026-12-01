import ArgumentParser
import Foundation
import LabCore

struct List: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ls",
        abstract: "List every lab on this Mac, running or stopped, with its nodes.",
        discussion: """
            Running labs show each node's live state and addresses. Stopped labs show the
            nodes in their lab file. A lab stays listed until \(Product.name) destroy deletes it.
            """
    )
    @OptionGroup var global: GlobalOptions
    @Flag(help: "Only running labs.") var running = false

    func run() async throws {
        var labs = LabRegistry.shared.list()
        if running { labs = labs.filter(\.isRunning) }
        // Running labs first, each group by name.
        labs.sort { ($0.isRunning ? 0 : 1, $0.name) < ($1.isRunning ? 0 : 1, $1.name) }
        let listings = labs.map(LabListing.init)
        if global.json {
            try Output.json(listings)
            return
        }
        if listings.isEmpty {
            Term.info(running ? "No running labs" : "No labs. Start one with \(Product.name) up")
            return
        }
        for (index, lab) in listings.enumerated() {
            if index > 0 { Term.line("") }
            Term.line(lab.headline)
            for line in lab.nodeLines { Term.line("  " + line) }
        }
        let up = listings.filter { $0.state == "running" }.count
        Term.line("")
        Term.line("\(Output.plural(listings.count, "lab")): \(up) running, \(listings.count - up) stopped")
    }
}

/// One lab in `vz ls`, text and JSON.
struct LabListing: Encodable {
    struct NodeLine: Encodable {
        let name: String
        /// Live state of a running lab ("running", "paused", "installing 42%"...);
        /// nil for a stopped lab.
        let state: String?
        let addresses: [String]
    }

    let name: String
    /// "running" or "stopped".
    let state: String
    let pid: Int32?
    /// Nil when unknown: a lab last started by an older vz.
    let file: String?
    let stateDirectory: String
    let nodes: [NodeLine]
    /// Why the nodes could not be listed, if they could not.
    let note: String?

    init(_ entry: LabEntry) {
        name = entry.name
        state = entry.isRunning ? "running" : "stopped"
        pid = entry.pid
        file = entry.file
        stateDirectory = entry.state
        var note: String?
        if entry.isRunning {
            nodes = Self.liveNodes(entry, note: &note)
        } else {
            nodes = Self.fileNodes(entry, note: &note)
        }
        self.note = note
    }

    /// Asks the lab process for its nodes.
    static func liveNodes(_ entry: LabEntry, note: inout String?) -> [NodeLine] {
        let socket = StateDirectory(root: URL(fileURLWithPath: entry.state)).controlSocket.path
        do {
            let response = try ControlChannel.call(socket: socket, request: ControlRequest(op: "status"))
            return (response.result?.nodes ?? []).map { node in
                NodeLine(name: node.name, state: node.state, addresses: node.interfaces.compactMap(\.ip))
            }
        } catch {
            note = "cannot ask the lab process: \(error)"
            return []
        }
    }

    /// Reads the node names from the lab file.
    static func fileNodes(_ entry: LabEntry, note: inout String?) -> [NodeLine] {
        guard let file = entry.file else {
            note = "lab file unknown: last started by an older \(Product.name)"
            return []
        }
        guard let loaded = try? LabLoader.load(file: file) else {
            note = "lab file not found"
            return []
        }
        return loaded.lab.nodes.map { NodeLine(name: $0.name, state: nil, addresses: []) }
    }

    var headline: String {
        var parts = [name, state]
        if let pid { parts.append("pid \(pid)") }
        parts.append(file.map { Term.displayPath($0, limit: 70) } ?? Term.displayPath(stateDirectory, limit: 70))
        return parts.joined(separator: "  ")
    }

    var nodeLines: [String] {
        if let note { return [note] }
        if nodes.isEmpty { return ["no nodes"] }
        let width = nodes.map(\.name.count).max() ?? 0
        if state == "stopped" {
            return [nodes.map(\.name).joined(separator: ", ")]
        }
        let stateWidth = nodes.compactMap(\.state?.count).max() ?? 0
        return nodes.map { node in
            let name = node.name.padding(toLength: width, withPad: " ", startingAt: 0)
            let status = (node.state ?? "").padding(toLength: stateWidth, withPad: " ", startingAt: 0)
            return "\(name)  \(status)  \(node.addresses.joined(separator: ", "))"
                .trimmingCharacters(in: .whitespaces)
        }
    }
}

struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ls",
        abstract: "Show nodes: state, resources, NICs, MACs, IP addresses.",
        aliases: ["status"]
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to show. Default: all.") var nodes: [String] = []

    func run() async throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "status", nodes: nodes))
        if global.json {
            try Output.json(result)
            return
        }
        let listed = result.nodes ?? []
        if listed.isEmpty {
            Term.info("No nodes")
            return
        }
        var notes: [String] = []
        for node in listed {
            Term.section("\(node.name)  \(node.state)  \(node.cpus) cpus  \(node.memory)")
            if node.interfaces.isEmpty { continue }
            var rows: [[String]] = []
            for interface in node.interfaces {
                notes.append(contentsOf: Self.notes(node.name, interface))
                rows.append([
                    interface.name,
                    interface.mac,
                    interface.attach ?? "",
                    interface.connected ? "up" : "down",
                    interface.ip ?? "",
                ])
            }
            Term.table(["NIC", "MAC", "Attach", "Plug", "Address"], rows)
        }
        Term.warnings(notes)
    }
}

extension Status {
    /// A line when the address is not the reservation, saying what is known about why.
    static func notes(_ node: String, _ interface: InterfaceReport) -> [String] {
        guard let ip = interface.ip, let source = interface.ipSource else { return [] }
        let port = "\(node)/\(interface.name)"
        let restore = "Run \(Product.name) down and \(Product.name) up to restore it."
        switch source {
        case .reservation:
            // The DHCP server holds the reservation and hands out that address.
            return []
        case .reserved:
            return [
                "\(port): macOS's DHCP server does not hold its reservation \(ip) (/etc/bootptab), and no lease was found. \(restore)"
            ]
        case .lease:
            guard let reserved = interface.reservedIP, reserved != ip else { return [] }
            // A lease by MAC means the client id is the MAC: the reservation itself is missing.
            return [
                "\(port) is using \(ip) from the DHCP pool: macOS's DHCP server no longer holds its reservation \(reserved) (/etc/bootptab). "
                    + "This happens when a node restarts while another NAT lab runs. \(restore)"
            ]
        case .hostname:
            guard let reserved = interface.reservedIP, reserved != ip else { return [] }
            return [
                "\(port) is using \(ip), not its reservation \(reserved): the guest's DHCP client id is not its MAC. "
                    + "Set dhcp-identifier: mac in its network-config."
            ]
        }
    }
}

struct Topology: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show switches, links and what is plugged where.")
    @OptionGroup var global: GlobalOptions

    func run() async throws {
        let loaded = try global.loadLab()
        let report = TopologyReport(lab: loaded.lab)
        if global.json {
            try Output.json(report)
        } else {
            render(report)
        }
    }

    private func render(_ report: TopologyReport) {
        Term.section("Switches")
        if report.switches.isEmpty {
            Term.line("none")
        } else {
            let showIPv6 = report.switches.contains { $0.ipv6Prefix != nil }
            var headers = ["Name", "Mode", "MTU", "IPv4"]
            if showIPv6 { headers.append("IPv6") }
            Term.table(
                headers,
                report.switches.map { item in
                    var row = [item.name, item.mode, String(item.mtu), item.ipv4Subnet ?? ""]
                    if showIPv6 { row.append(item.ipv6Prefix ?? "") }
                    return row
                }
            )
        }

        Term.section("Links")
        if report.links.isEmpty {
            Term.line("none")
        } else {
            Term.table(
                ["Name", "MTU", "Ends"],
                report.links.map { item in
                    let ends = item.ends.map { "\($0.node)/\($0.interface)" }.joined(separator: ", ")
                    return [item.name, String(item.mtu), ends]
                }
            )
        }

        var ports: [[String]] = []
        for item in report.switches {
            for member in item.members {
                ports.append(["switch/\(item.name)", member.node, member.interface, member.mac])
            }
        }
        for item in report.links {
            for member in item.ends {
                ports.append(["link/\(item.name)", member.node, member.interface, member.mac])
            }
        }
        for member in report.free {
            ports.append(["free", member.node, member.interface, member.mac])
        }
        Term.section("Ports")
        if ports.isEmpty {
            Term.line("none")
        } else {
            Term.table(["Attach", "Node", "NIC", "MAC"], ports)
        }
    }
}

struct TopologyReport: Encodable {
    struct Member: Encodable {
        var node: String
        var interface: String
        var mac: String
    }

    struct SwitchView: Encodable {
        var name: String
        var mode: String
        var ipv4Subnet: String?
        var ipv6Prefix: String?
        var mtu: Int
        var members: [Member]
    }

    struct LinkView: Encodable {
        var name: String
        var mtu: Int
        var ends: [Member]
    }

    var switches: [SwitchView]
    var links: [LinkView]
    var free: [Member]

    init(lab: Lab) {
        switches = lab.switches.keys.sorted().map { name in
            let item = lab.switches[name]!
            let members = lab.nodes.flatMap { node in
                node.interfaces.compactMap { interface -> Member? in
                    guard case .switch(let attached) = interface.attach, attached == name else { return nil }
                    let mac = StableIdentifiers.effectiveMAC(lab: lab.name, node: node.name, interface: interface)
                    return Member(node: node.name, interface: interface.name, mac: mac.description)
                }
            }
            return SwitchView(
                name: name,
                mode: item.mode.rawValue,
                ipv4Subnet: item.ipv4Subnet?.description,
                ipv6Prefix: item.ipv6Prefix?.description,
                mtu: item.mtu,
                members: members
            )
        }
        links = lab.links.keys.sorted().map { name in
            let item = lab.links[name]!
            let ends = lab.nodes.flatMap { node in
                node.interfaces.compactMap { interface -> Member? in
                    guard case .link(let attached) = interface.attach, attached == name else { return nil }
                    let mac = StableIdentifiers.effectiveMAC(lab: lab.name, node: node.name, interface: interface)
                    return Member(node: node.name, interface: interface.name, mac: mac.description)
                }
            }
            return LinkView(name: name, mtu: item.mtu, ends: ends)
        }
        free = lab.nodes.flatMap { node in
            node.interfaces.compactMap { interface -> Member? in
                guard interface.attach == nil else { return nil }
                let mac = StableIdentifiers.effectiveMAC(lab: lab.name, node: node.name, interface: interface)
                return Member(node: node.name, interface: interface.name, mac: mac.description)
            }
        }
    }
}

struct Logs: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show saved console logs (needs consoleLog: true).")
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Node name.") var node: String
    @Option(help: "Boot to show: 0 = latest, 1 = previous, ...") var boot: Int = 0
    @Flag(name: .long, help: "Keep printing new output. -f is the lab file.") var follow = false

    func run() async throws {
        let loaded = try global.loadLab()
        guard loaded.lab.node(named: node) != nil else {
            throw global.fail("unknown node '\(node)'")
        }
        let logs = loaded.stateDirectory.node(node).consoleLogs()
        guard logs.indices.contains(boot) else {
            throw global.fail(
                "node '\(node)' has no console log for boot \(boot). Enable consoleLog and start the node."
            )
        }
        let url = logs[boot]
        if global.json && !follow {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            try Output.jsonObject(["file": url.path, "boot": boot, "text": text])
            return
        }
        try printFile(url)
        guard follow else { return }
        var offset = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt64 ?? 0
        while true {
            try await Task.sleep(nanoseconds: 200_000_000)
            let handle = try FileHandle(forReadingFrom: url)
            try handle.seek(toOffset: offset)
            let data = handle.readDataToEndOfFile()
            try handle.close()
            if !data.isEmpty {
                offset += UInt64(data.count)
                FileHandle.standardOutput.write(data)
            }
        }
    }

    func printFile(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        if !data.isEmpty { FileHandle.standardOutput.write(data) }
    }
}
