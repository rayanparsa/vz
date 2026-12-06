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
            if running {
                Term.info("No running labs", next: ["\(Product.name) up"])
            } else {
                Term.info("No labs yet", next: ["\(Product.name) init --example 14", "\(Product.name) up"])
            }
            return
        }
        Term.gap()
        // Lab lines share their columns, so names, states and files line up down the list.
        let heads = Term.grid(listings.map(\.headline))
        var lines: [String] = []
        for (index, lab) in listings.enumerated() {
            lines.append(heads[index])
            lines += lab.nodeLines
        }
        Screen.print(lines.joined(separator: "\n"))
        let up = listings.filter { $0.state == "running" }.count
        let down = listings.count - up
        Term.summary(
            [Output.plural(listings.count, "lab")] + (up > 0 ? ["\(up) running"] : [])
                + (down > 0 ? ["\(down) stopped"] : [])
        )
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

    /// Cells of the lab line: dot, name, state, pid, file.
    var headline: [String] {
        let shown = Term.state(state)
        return [
            shown.dot + " " + (state == "running" ? name.bold : name),
            shown.word,
            pid.map { "pid \($0)".dim } ?? "",
            (file.map { Term.displayPath($0, limit: 70) } ?? Term.displayPath(stateDirectory, limit: 70)).dim,
        ]
    }

    /// The nodes as a tree under the lab line.
    var nodeLines: [String] {
        let indent = Term.indent + "  "
        if let note { return [indent + Glyph.last.dim + " " + note.dim] }
        if nodes.isEmpty { return [indent + Glyph.last.dim + " " + "no nodes".dim] }
        if state == "stopped" {
            return [indent + Glyph.last.dim + " " + nodes.map(\.name).joined(separator: ", ").dim]
        }
        let rows = nodes.enumerated().map { index, node in
            let shown = Term.state(node.state ?? "")
            return [
                Term.branch(index, of: nodes.count) + " " + node.name, shown.dot + " " + shown.word,
                node.addresses.joined(separator: ", "),
            ]
        }
        return Term.grid(rows, indent: indent)
    }
}

struct Status: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ls",
        abstract: "Show nodes: state, resources, NICs, MACs, IP addresses.",
        aliases: ["status"]
    )
    @OptionGroup var global: GlobalOptions
    @Argument(help: "Nodes to show. Default: all.", completion: .nodes) var nodes: [String] = []

    func run() async throws {
        let loaded = try global.loadLab()
        let result = try global.control(loaded, ControlRequest(op: "status", nodes: nodes))
        if global.json {
            try Output.json(result)
            return
        }
        let listed = result.nodes ?? []
        if listed.isEmpty {
            Term.info("No nodes running", next: ["\(Product.name) up"])
            return
        }
        render(listed, lab: result.name ?? loaded.lab.name)
    }

    /// A tree: one line per node, its NICs under it. Columns line up across all nodes.
    ///
    ///     ● r1   running   2 cpus  2GiB
    ///       ├─ eth0   switch/lan   ▲ up    10.114.0.11   52:54:00:14:01:00
    ///       └─ eth1   link/r1-r2   ▼ down                52:54:00:14:01:01
    func render(_ listed: [NodeReport], lab: String) {
        var notes: [String] = []
        let counts = Dictionary(grouping: listed, by: \.state).map { state, nodes in
            "\(nodes.count) \(state)"
        }.sorted()
        Term.header(lab, [Output.plural(listed.count, "node")] + counts)
        Term.gap()

        let nodeRows = Term.grid(
            listed.map { node in
                let shown = Term.state(node.state)
                return [
                    shown.dot + " " + node.name.bold, shown.word, Output.plural(node.cpus, "cpu").dim, node.memory.dim,
                ]
            }
        )
        var nicRows: [[String]] = []
        var owners: [Int] = []
        for (index, node) in listed.enumerated() {
            for (position, interface) in node.interfaces.enumerated() {
                // Addresses only mean something once the guest runs (not while installing).
                let live = node.state == "running" || node.state == "paused"
                let warnings = live ? Self.notes(node.name, interface) : []
                notes.append(contentsOf: warnings)
                var address = interface.ip ?? ""
                if !warnings.isEmpty { address = (address + " " + Glyph.warn).yellow }
                nicRows.append([
                    Term.branch(position, of: node.interfaces.count) + " " + interface.name,
                    (interface.attach ?? "unattached").dim,
                    Term.plug(interface.connected),
                    address,
                    interface.mac.dim,
                ])
                owners.append(index)
            }
        }
        let nicLines = Term.grid(nicRows, indent: Term.indent + "  ")
        var lines: [String] = []
        for (index, row) in nodeRows.enumerated() {
            lines.append(row)
            lines += zip(owners, nicLines).filter { $0.0 == index }.map(\.1)
        }
        Screen.print(lines.joined(separator: "\n"))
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
            render(report, lab: loaded.lab.name)
        }
    }

    /// Switches with their ports as a tree, then links and free NICs:
    ///
    ///     switches
    ///       lan   nat   10.30.0.0/24
    ///         ├─ vm1/eth0   52:54:00:30:01:00
    ///         └─ vm2/eth0   52:54:00:30:02:00
    ///     links
    ///       r1-r2   r1/to-r2 ↔ r2/to-r1
    private func render(_ report: TopologyReport, lab: String) {
        Term.header(
            lab,
            [
                Output.plural(report.switches.count, "switch"), Output.plural(report.links.count, "link"),
            ]
        )
        let indent = Term.indent + "  "
        func mtu(_ value: Int) -> String { value == 1500 ? "" : "mtu \(value)".yellow }
        func port(_ member: TopologyReport.Member) -> String {
            member.node.bold + "/".dim + member.interface
        }

        Term.section("switches")
        if report.switches.isEmpty {
            Screen.print(indent + "none".dim)
        } else {
            let heads = Term.grid(
                report.switches.map { item in
                    [item.name.cyan, item.mode, item.ipv4Subnet ?? "", item.ipv6Prefix ?? "", mtu(item.mtu)]
                },
                indent: indent
            )
            var lines: [String] = []
            for (index, item) in report.switches.enumerated() {
                lines.append(heads[index])
                if item.members.isEmpty {
                    lines.append(indent + "  " + Glyph.last.dim + " " + "nothing plugged in".dim)
                    continue
                }
                lines += Term.grid(
                    item.members.enumerated().map { position, member in
                        [Term.branch(position, of: item.members.count) + " " + port(member), member.mac.dim]
                    },
                    indent: indent + "  "
                )
            }
            Screen.print(lines.joined(separator: "\n"))
        }

        Term.section("links")
        if report.links.isEmpty {
            Screen.print(indent + "none".dim)
        } else {
            Term.printGrid(
                report.links.map { item in
                    let ends = item.ends.map(port).joined(separator: " \(Glyph.both.dim) ")
                    return [item.name.cyan, ends, mtu(item.mtu)]
                },
                indent: indent
            )
        }

        if !report.free.isEmpty {
            Term.section("not attached")
            Term.printGrid(report.free.map { [port($0), $0.mac.dim] }, indent: indent)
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
    @Argument(help: "Node name.", completion: .nodes) var node: String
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
