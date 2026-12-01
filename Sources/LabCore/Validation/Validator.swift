// Validator.swift
//
// Rules that decoding alone cannot check: name formats, value ranges,
// references between sections, link endpoints, subnet overlap, DHCP
// reservations, port forwarding and vmnet limits. Every problem is collected,
// so the user sees all of them at once.

import Foundation

/// Facts about this Mac that validation can only warn about.
/// Defaults assume the host can do everything, so tests stay stable.
public struct HostCapabilities: Sendable, Equatable {
    public var nestedVirtualization: Bool

    public init(nestedVirtualization: Bool = true) {
        self.nestedVirtualization = nestedVirtualization
    }

    public static let assumed = HostCapabilities()
}

public struct Validator: Sendable {
    /// vmnet documents these limits for its legacy interface API. They may or
    /// may not apply to VZVmnetNetworkDeviceAttachment, so they are warnings.
    public static let vmnetInterfacesPerNode = 4
    public static let vmnetInterfacesTotal = 32

    public static let mtuRange = 1280...65535
    public static let portRange = 1...65535

    public init() {}

    public func validate(_ lab: Lab, host: HostCapabilities = .assumed) -> [ValidationIssue] {
        var run = Run(lab: lab, host: host)
        run.checkTop()
        run.checkStorages()
        run.checkNodes()
        run.checkLinks()
        run.checkSwitches()
        run.checkLimits()
        return run.issues
    }
}

// MARK: - Name formats

enum NameRules {
    /// Lab, node, storage, link and switch names: ^[a-z][a-z0-9-]{0,62}$
    static func isValidName(_ name: String) -> Bool {
        guard let first = name.first, ("a"..."z").contains(first), name.count <= 63 else { return false }
        return name.allSatisfy { ("a"..."z").contains($0) || $0.isASCIIDigit || $0 == "-" }
    }

    /// Interface labels: ^[a-zA-Z][a-zA-Z0-9._-]{0,14}$
    static func isValidInterfaceName(_ name: String) -> Bool {
        guard let first = name.first, first.isASCIILetter, name.count <= 15 else { return false }
        return name.allSatisfy { $0.isASCIILetter || $0.isASCIIDigit || "._-".contains($0) }
    }

    /// VirtioFS tags: ^[A-Za-z0-9][A-Za-z0-9._-]{0,35}$
    static func isValidTag(_ tag: String) -> Bool {
        guard let first = tag.first, first.isASCIILetter || first.isASCIIDigit, tag.count <= 36 else { return false }
        return tag.allSatisfy { $0.isASCIILetter || $0.isASCIIDigit || "._-".contains($0) }
    }

    static let nameHint = "use lowercase letters, digits and '-', starting with a letter"
}

extension Character {
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
}

// MARK: - Run

private struct Run {
    let lab: Lab
    let host: HostCapabilities
    var issues: [ValidationIssue] = []

    /// Every interface that is plugged into a given link or switch.
    var linkEnds: [String: [(node: String, path: String, connected: Bool)]] = [:]
    var switchMembers: [String: [(node: String, interface: Interface)]] = [:]

    init(lab: Lab, host: HostCapabilities) {
        self.lab = lab
        self.host = host
    }

    mutating func error(_ path: String, _ message: String) { issues.append(ValidationIssue(.error, path, message)) }
    mutating func warning(_ path: String, _ message: String) { issues.append(ValidationIssue(.warning, path, message)) }

    mutating func checkName(_ name: String, _ path: String, _ what: String) {
        if !NameRules.isValidName(name) {
            error(path, "invalid \(what) name '\(name)': \(NameRules.nameHint)")
        }
    }

    // MARK: Top level

    mutating func checkTop() {
        if lab.schemaVersion != Lab.supportedSchemaVersion {
            error(
                "schemaVersion",
                "unsupported schemaVersion \(lab.schemaVersion), this \(Product.name) reads version \(Lab.supportedSchemaVersion)"
            )
        }
        checkName(lab.name, "name", "lab")
        if let state = lab.state, state.isEmpty {
            error("state", "must not be empty")
        }
        if lab.nodes.isEmpty {
            warning("nodes", "the lab has no nodes")
        }
    }

    // MARK: Storages

    mutating func checkStorages() {
        for name in lab.storages.keys.sorted() {
            let storage = lab.storages[name]!
            let path = "storages.\(name)"
            checkName(name, path, "storage")
            checkDiskFile(storage.path, size: storage.size, readOnly: false, path: path)
        }
    }

    /// Format and size rules shared by storages and disks with a path.
    mutating func checkDiskFile(_ file: String, size: ByteSize?, readOnly: Bool, path: String) {
        if file.isEmpty {
            error("\(path).path", "must not be empty")
            return
        }
        guard let format = Disk.Format(path: file) else {
            error("\(path).path", "unknown disk format for '\(file)': use .asif, .raw, .img, .iso or .ipsw")
            return
        }
        if format == .iso, size != nil {
            error("\(path).size", "an ISO image cannot be created; remove size")
        }
        if format == .ipsw, size != nil {
            error("\(path).size", "a restore image cannot be created; remove size")
        }
        if let size, size.bytes == 0 {
            error("\(path).size", "must be larger than 0")
        }
        if size != nil, readOnly {
            warning("\(path).size", "size only creates missing files or grows overlays, but the disk is read-only")
        }
    }

    // MARK: Nodes

    mutating func checkNodes() {
        var nodeIndex: [String: Int] = [:]
        var macs: [MACAddress: String] = [:]
        var writableStorageUsers: [String: [String]] = [:]
        var writableFileUsers: [String: [String]] = [:]
        var anyFileUsers: [String: [String]] = [:]

        for (i, node) in lab.nodes.enumerated() {
            let p = "nodes[\(i)]"
            checkName(node.name, "\(p).name", "node")
            if let first = nodeIndex[node.name] {
                error("\(p).name", "duplicate node name '\(node.name)', already used by nodes[\(first)]")
            } else {
                nodeIndex[node.name] = i
            }

            if node.cpus < 1 {
                error("\(p).cpus", "must be at least 1")
            }
            if node.nestedVirtualization && !host.nestedVirtualization {
                warning(
                    "\(p).nestedVirtualization",
                    "this Mac does not support nested virtualization (needs M3 or newer)"
                )
            }
            if node.memory.bytes == 0 || node.memory.bytes % (1 << 20) != 0 {
                error("\(p).memory", "must be a non-zero multiple of 1MiB")
            }

            checkDisks(node, p, &writableStorageUsers, &writableFileUsers, &anyFileUsers)

            if let seed = node.`init`, seed.isEmpty {
                error("\(p).init", "must not be empty")
            }

            checkShares(node, p)

            for (j, display) in node.displays.enumerated() {
                if !Display.widthRange.contains(display.width) {
                    error("\(p).displays[\(j)].width", "must be in \(Display.widthRange)")
                }
                if !Display.heightRange.contains(display.height) {
                    error("\(p).displays[\(j)].height", "must be in \(Display.heightRange)")
                }
            }
            if node.clipboard && node.displays.isEmpty {
                error("\(p).clipboard", "clipboard needs at least one display")
            }
            if let sound = node.sound, !sound.isEnabled {
                warning("\(p).sound", "both output and input are false; remove sound or enable one")
            }

            var seenUSB: Set<USBDevice> = []
            for (j, device) in node.usb.enumerated() where !seenUSB.insert(device).inserted {
                warning("\(p).usb[\(j)]", "device \(device) is listed twice")
            }

            checkInterfaces(node, p, &macs)
        }

        for storage in writableStorageUsers.keys.sorted() {
            let users = Set(writableStorageUsers[storage]!).sorted()
            if users.count > 1 {
                warning(
                    "storages.\(storage)",
                    "writable storage is used by \(Self.list(users)); do not run them at the same time"
                )
            }
        }
        for file in writableFileUsers.keys.sorted() {
            let writers = Set(writableFileUsers[file]!).sorted()
            let users = Set(anyFileUsers[file] ?? []).sorted()
            if users.count > 1 {
                warning(
                    "nodes",
                    "'\(file)' is written by \(Self.list(writers)) and also used by \(Self.list(users)); do not run them at the same time"
                )
            }
        }
    }

    mutating func checkDisks(
        _ node: Node,
        _ p: String,
        _ writableStorageUsers: inout [String: [String]],
        _ writableFileUsers: inout [String: [String]],
        _ anyFileUsers: inout [String: [String]]
    ) {
        if node.disks.isEmpty {
            error("\(p).disks", "a node needs at least one disk")
        }
        for (j, disk) in node.disks.enumerated() {
            let dp = "\(p).disks[\(j)]"
            let writable = !disk.readOnly && !disk.overlay

            switch (disk.path, disk.storage) {
            case (nil, nil):
                error(dp, "set either path or storage")
            case (.some, .some):
                error(dp, "set either path or storage, not both")
            case (.some(let file), nil):
                checkDiskFile(file, size: disk.size, readOnly: disk.readOnly, path: dp)
                if disk.format == .iso, !disk.readOnly {
                    warning("\(dp).readOnly", "ISO images are always attached read-only; add readOnly: true")
                }
                if disk.format == .ipsw, disk.overlay || disk.cache {
                    error("\(dp).overlay", "a restore image is installer media; remove overlay and cache")
                }
                anyFileUsers[file, default: []].append(node.name)
                if writable, disk.format?.isReadOnlyMedia != true {
                    writableFileUsers[file, default: []].append(node.name)
                }
            case (nil, .some(let name)):
                if disk.size != nil {
                    error("\(dp).size", "size belongs to the storage definition, not to the disk")
                }
                if lab.storages[name] == nil {
                    error("\(dp).storage", "unknown storage '\(name)'")
                } else if writable {
                    writableStorageUsers[name, default: []].append(node.name)
                }
            }

            if disk.cache && !disk.overlay {
                error("\(dp).cache", "cache needs overlay: true")
            }
            if disk.connected != nil && disk.bus != .usb {
                error("\(dp).connected", "only USB disks can be connected or disconnected")
            }
        }
    }

    mutating func checkShares(_ node: Node, _ p: String) {
        var tags: [String: Int] = [:]
        for (j, share) in node.shares.enumerated() {
            let sp = "\(p).shares[\(j)]"
            if !NameRules.isValidTag(share.tag) {
                error("\(sp).tag", "invalid tag '\(share.tag)': use letters, digits, '.', '_' and '-' (max 36)")
            }
            if Share.reservedTags.contains(share.tag) {
                error("\(sp).tag", "tag '\(share.tag)' is reserved")
            }
            if let first = tags[share.tag] {
                error("\(sp).tag", "duplicate tag '\(share.tag)', already used by shares[\(first)]")
            } else {
                tags[share.tag] = j
            }
            if share.path.isEmpty {
                error("\(sp).path", "must not be empty")
            }
        }
    }

    mutating func checkInterfaces(_ node: Node, _ p: String, _ macs: inout [MACAddress: String]) {
        var names: [String: Int] = [:]
        for (j, interface) in node.interfaces.enumerated() {
            let ip = "\(p).interfaces[\(j)]"
            if !NameRules.isValidInterfaceName(interface.name) {
                error(
                    "\(ip).name",
                    "invalid interface name '\(interface.name)': letters, digits, '.', '_', '-', max 15, starting with a letter"
                )
            }
            if let first = names[interface.name] {
                error(
                    "\(ip).name",
                    "duplicate interface name '\(interface.name)', already used by interfaces[\(first)]"
                )
            } else {
                names[interface.name] = j
            }

            if let mac = interface.mac {
                if mac.isMulticast {
                    error("\(ip).mac", "\(mac) is a multicast address; the first byte must be even")
                }
                if let other = macs[mac] {
                    error("\(ip).mac", "MAC \(mac) is already used by \(other)")
                } else {
                    macs[mac] = "\(node.name)/\(interface.name)"
                }
            }

            switch interface.attach {
            case nil:
                if interface.connected != nil {
                    error("\(ip).connected", "a free interface (no attach) cannot be connected or disconnected")
                }
            case .switch(let name):
                if lab.switches[name] == nil {
                    error("\(ip).attach", "unknown switch '\(name)'")
                } else {
                    switchMembers[name, default: []].append((node.name, interface))
                }
            case .link(let name):
                if lab.links[name] == nil {
                    error("\(ip).attach", "unknown link '\(name)'")
                } else {
                    linkEnds[name, default: []].append((node.name, ip, interface.isConnectedAtBoot))
                }
            }
        }
    }

    // MARK: Links

    mutating func checkLinks() {
        for name in lab.links.keys.sorted() {
            let link = lab.links[name]!
            let p = "links.\(name)"
            checkName(name, p, "link")
            if !Validator.mtuRange.contains(link.mtu) {
                error("\(p).mtu", "must be in \(Validator.mtuRange)")
            }
            if let buffer = link.buffer, buffer < .mebibytes(1) || buffer > .mebibytes(256) {
                warning("\(p).buffer", "unusual buffer size \(buffer); 1MiB to 256MiB is expected")
            }

            let ends = linkEnds[name] ?? []
            switch ends.count {
            case 0:
                warning(p, "link is not used by any interface")
            case 1:
                error(p, "link has only one end (\(ends[0].node)); a cable needs exactly two")
            case 2 where ends[0].node == ends[1].node:
                error(p, "both ends are on node '\(ends[0].node)'; a cable must join two different nodes")
            case 2:
                if ends[0].connected != ends[1].connected {
                    warning(
                        p,
                        "ends disagree: \(ends[0].path) starts \(ends[0].connected ? "connected" : "disconnected"), "
                            + "\(ends[1].path) starts \(ends[1].connected ? "connected" : "disconnected")"
                    )
                }
            default:
                let nodes = ends.map(\.node)
                error(
                    p,
                    "link has \(ends.count) ends (\(nodes.joined(separator: ", "))); a cable joins exactly two, use a switch for more"
                )
            }
        }
    }

    // MARK: Switches

    mutating func checkSwitches() {
        let names = lab.switches.keys.sorted()
        var hostPorts: [String: String] = [:]

        for name in names {
            let sw = lab.switches[name]!
            let p = "switches.\(name)"
            checkName(name, p, "switch")

            if !Validator.mtuRange.contains(sw.mtu) {
                error("\(p).mtu", "must be in \(Validator.mtuRange)")
            }
            if let subnet = sw.ipv4Subnet {
                if subnet.prefixLength > 30 {
                    error("\(p).ipv4Subnet", "/\(subnet.prefixLength) is too small; use /30 or larger")
                }
                if subnet.hasHostBits {
                    warning(
                        "\(p).ipv4Subnet",
                        "\(subnet.address)/\(subnet.prefixLength) has host bits set; \(subnet) will be used"
                    )
                }
            }
            if (switchMembers[name] ?? []).isEmpty {
                warning(p, "switch has no interfaces attached")
            }

            checkReservations(name, sw, p)
            checkPortForwarding(name, sw, p, &hostPorts)
        }

        for (a, first) in names.enumerated() {
            guard let s1 = lab.switches[first]!.ipv4Subnet else { continue }
            for second in names[(a + 1)...] {
                guard let s2 = lab.switches[second]!.ipv4Subnet else { continue }
                if s1.overlaps(s2) {
                    error("switches.\(second).ipv4Subnet", "\(s2) overlaps \(s1) of switch '\(first)'")
                }
            }
        }
    }

    mutating func checkReservations(_ name: String, _ sw: Switch, _ p: String) {
        if !sw.dhcp, !sw.dhcpReservations.isEmpty {
            error("\(p).dhcpReservations", "reservations need dhcp: true")
        }
        let memberMACs = Set((switchMembers[name] ?? []).compactMap(\.interface.mac))
        var ips: [IPv4Address: Int] = [:]
        var macs: [MACAddress: Int] = [:]

        for (k, reservation) in sw.dhcpReservations.enumerated() {
            let rp = "\(p).dhcpReservations[\(k)]"
            if !memberMACs.contains(reservation.mac) {
                error(
                    "\(rp).mac",
                    "no interface on switch '\(name)' has MAC \(reservation.mac); set the same mac on the interface"
                )
            }
            if let first = macs[reservation.mac] {
                error("\(rp).mac", "MAC \(reservation.mac) is already reserved by dhcpReservations[\(first)]")
            } else {
                macs[reservation.mac] = k
            }
            if let first = ips[reservation.ipv4] {
                error("\(rp).ipv4", "\(reservation.ipv4) is already reserved by dhcpReservations[\(first)]")
            } else {
                ips[reservation.ipv4] = k
            }
            if let subnet = sw.ipv4Subnet {
                if !subnet.contains(reservation.ipv4) {
                    error("\(rp).ipv4", "\(reservation.ipv4) is outside \(subnet)")
                } else if reservation.ipv4 == subnet.network || reservation.ipv4 == subnet.broadcast {
                    error("\(rp).ipv4", "\(reservation.ipv4) is the network or broadcast address of \(subnet)")
                } else if reservation.ipv4 == subnet.firstHost {
                    error("\(rp).ipv4", "\(reservation.ipv4) is the Mac's address on this switch")
                }
            }
        }
    }

    mutating func checkPortForwarding(_ name: String, _ sw: Switch, _ p: String, _ hostPorts: inout [String: String]) {
        if sw.mode == .host, !sw.portForwarding.isEmpty {
            error("\(p).portForwarding", "port forwarding needs NAT; set nat4 or nat6 to true")
        }
        let reserved = Set(sw.dhcpReservations.map(\.ipv4.description))

        for (k, rule) in sw.portForwarding.enumerated() {
            let rp = "\(p).portForwarding[\(k)]"
            if !Validator.portRange.contains(rule.hostPort) {
                error("\(rp).hostPort", "must be in \(Validator.portRange)")
            }
            if !Validator.portRange.contains(rule.guestPort) {
                error("\(rp).guestPort", "must be in \(Validator.portRange)")
            }

            let key = "\(rule.protocol.rawValue)/\(rule.resolvedFamily.rawValue)/\(rule.hostPort)"
            if let other = hostPorts[key] {
                error(
                    "\(rp).hostPort",
                    "\(rule.protocol.rawValue) port \(rule.hostPort) on the Mac is already forwarded by \(other)"
                )
            } else {
                hostPorts[key] = rp
            }

            switch rule.resolvedFamily {
            case .ipv4:
                guard let address = IPv4Address(parsing: rule.address) else {
                    error("\(rp).address", "'\(rule.address)' is not an IPv4 address")
                    continue
                }
                if sw.mode == .shared, !sw.nat4 {
                    error("\(rp).family", "IPv4 forwarding needs nat4: true")
                }
                if let subnet = sw.ipv4Subnet, !subnet.contains(address) {
                    error("\(rp).address", "\(address) is outside \(subnet)")
                }
                if !reserved.contains(address.description) {
                    warning("\(rp).address", "\(address) has no DHCP reservation, so no node is guaranteed to have it")
                }
            case .ipv6:
                if !IPv6.isValidAddress(rule.address) {
                    error("\(rp).address", "'\(rule.address)' is not an IPv6 address")
                }
                if sw.mode == .shared, !sw.nat6 {
                    error("\(rp).family", "IPv6 forwarding needs nat6: true")
                }
            }
        }
    }

    // MARK: vmnet limits

    mutating func checkLimits() {
        var total = 0
        for (i, node) in lab.nodes.enumerated() {
            let count = node.interfaces.filter {
                if case .switch = $0.attach { return true }
                return false
            }.count
            total += count
            if count > Validator.vmnetInterfacesPerNode {
                warning(
                    "nodes[\(i)].interfaces",
                    "\(count) interfaces on switches; vmnet documents a limit of \(Validator.vmnetInterfacesPerNode) per VM, links are not limited"
                )
            }
        }
        if total > Validator.vmnetInterfacesTotal {
            warning(
                "switches",
                "\(total) interfaces on switches in total; vmnet documents a limit of \(Validator.vmnetInterfacesTotal)"
            )
        }
    }

    static func list(_ names: [String]) -> String {
        names.map { "'\($0)'" }.joined(separator: ", ")
    }
}
