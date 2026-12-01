// Network.swift
//
// Switch, Link and Interface models, and the attach reference
// (switch/<name>, link/<name>).

import Foundation

// MARK: - Interface

public struct Interface: Sendable, Equatable {
    public var name: String
    public var attach: Attachment?
    public var mac: MACAddress?
    /// nil when not written in the file.
    public var connected: Bool?

    public init(name: String, attach: Attachment? = nil, mac: MACAddress? = nil, connected: Bool? = nil) {
        self.name = name
        self.attach = attach
        self.mac = mac
        self.connected = connected
    }

    public var isConnectedAtBoot: Bool { connected ?? true }
}

extension Interface: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case name, attach, mac, connected }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        attach = try c.decodeIfPresent(Attachment.self, forKey: .attach)
        mac = try c.decodeIfPresent(MACAddress.self, forKey: .mac)
        connected = try c.decodeIfPresent(Bool.self, forKey: .connected)
    }
}

/// What a NIC is plugged into.
public enum Attachment: Sendable, Hashable, CustomStringConvertible {
    case `switch`(String)
    case link(String)

    /// Parses "switch/<name>" or "link/<name>".
    public init?(parsing text: String) {
        let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        let name = String(parts[1])
        switch parts[0] {
        case "switch": self = .switch(name)
        case "link": self = .link(name)
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .switch(let name): "switch/\(name)"
        case .link(let name): "link/\(name)"
        }
    }
}

extension Attachment: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let attachment = Attachment(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not a valid attach value, expected switch/<name> or link/<name>")
        }
        self = attachment
    }
}

// MARK: - Link

/// A point-to-point cable between two NICs (socketpair).
public struct Link: Sendable, Equatable {
    public static let defaultMTU = 1500

    public var mtu: Int
    /// Advanced: socket buffer size. nil lets vz choose.
    public var buffer: ByteSize?

    public init(mtu: Int = Link.defaultMTU, buffer: ByteSize? = nil) {
        self.mtu = mtu
        self.buffer = buffer
    }
}

extension Link: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case mtu, buffer }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mtu = try c.decode(.mtu, default: Link.defaultMTU)
        buffer = try c.decodeIfPresent(ByteSize.self, forKey: .buffer)
    }
}

// MARK: - Switch

/// A vmnet network. The Mac is always a member.
public struct Switch: Sendable, Equatable {
    public static let defaultMTU = 1500

    public enum Mode: String, Sendable {
        /// VMNET_SHARED_MODE: NAT to the internet.
        case shared
        /// VMNET_HOST_MODE: VMs and the Mac only.
        case host
    }

    public var nat4: Bool
    public var nat6: Bool
    public var ipv4Subnet: IPv4Subnet?
    public var ipv6Prefix: IPv6Prefix?
    public var mtu: Int
    public var dhcp: Bool
    public var dhcpReservations: [DHCPReservation]
    public var dnsProxy: Bool
    public var routerAdvertisement: Bool
    public var portForwarding: [PortForward]

    public init(
        nat4: Bool = false,
        nat6: Bool = false,
        ipv4Subnet: IPv4Subnet? = nil,
        ipv6Prefix: IPv6Prefix? = nil,
        mtu: Int = Switch.defaultMTU,
        dhcp: Bool = true,
        dhcpReservations: [DHCPReservation] = [],
        dnsProxy: Bool = true,
        routerAdvertisement: Bool = true,
        portForwarding: [PortForward] = []
    ) {
        self.nat4 = nat4
        self.nat6 = nat6
        self.ipv4Subnet = ipv4Subnet
        self.ipv6Prefix = ipv6Prefix
        self.mtu = mtu
        self.dhcp = dhcp
        self.dhcpReservations = dhcpReservations
        self.dnsProxy = dnsProxy
        self.routerAdvertisement = routerAdvertisement
        self.portForwarding = portForwarding
    }

    public var mode: Mode { nat4 || nat6 ? .shared : .host }
}

extension Switch: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case nat4, nat6, ipv4Subnet, ipv6Prefix, mtu, dhcp, dhcpReservations
        case dnsProxy, routerAdvertisement, portForwarding
    }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nat4 = try c.decode(.nat4, default: false)
        nat6 = try c.decode(.nat6, default: false)
        ipv4Subnet = try c.decodeIfPresent(IPv4Subnet.self, forKey: .ipv4Subnet)
        ipv6Prefix = try c.decodeIfPresent(IPv6Prefix.self, forKey: .ipv6Prefix)
        mtu = try c.decode(.mtu, default: Switch.defaultMTU)
        dhcp = try c.decode(.dhcp, default: true)
        dhcpReservations = try c.decode(.dhcpReservations, default: [])
        dnsProxy = try c.decode(.dnsProxy, default: true)
        routerAdvertisement = try c.decode(.routerAdvertisement, default: true)
        portForwarding = try c.decode(.portForwarding, default: [])
    }
}

public struct DHCPReservation: Sendable, Equatable {
    public var mac: MACAddress
    public var ipv4: IPv4Address

    public init(mac: MACAddress, ipv4: IPv4Address) {
        self.mac = mac
        self.ipv4 = ipv4
    }
}

extension DHCPReservation: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case mac, ipv4 }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mac = try c.decode(MACAddress.self, forKey: .mac)
        ipv4 = try c.decode(IPv4Address.self, forKey: .ipv4)
    }
}

public struct PortForward: Sendable, Equatable {
    public enum TransportProtocol: String, Sendable, Decodable, CaseIterable { case tcp, udp }
    public enum Family: String, Sendable, Decodable, CaseIterable { case ipv4, ipv6 }

    public var `protocol`: TransportProtocol
    public var family: Family?
    public var hostPort: Int
    public var address: String
    public var guestPort: Int

    public init(
        protocol: TransportProtocol,
        family: Family? = nil,
        hostPort: Int,
        address: String,
        guestPort: Int
    ) {
        self.protocol = `protocol`
        self.family = family
        self.hostPort = hostPort
        self.address = address
        self.guestPort = guestPort
    }

    /// The written family, or the one inferred from the address.
    public var resolvedFamily: Family { family ?? (address.contains(":") ? .ipv6 : .ipv4) }
}

extension PortForward: Decodable {
    enum CodingKeys: String, CodingKey, CaseIterable { case `protocol`, family, hostPort, address, guestPort }

    public init(from decoder: Decoder) throws {
        try decoder.rejectUnknownKeys(CodingKeys.self)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        `protocol` = try c.decode(TransportProtocol.self, forKey: .protocol)
        family = try c.decodeIfPresent(Family.self, forKey: .family)
        hostPort = try c.decode(Int.self, forKey: .hostPort)
        address = try c.decode(String.self, forKey: .address)
        guestPort = try c.decode(Int.self, forKey: .guestPort)
    }
}
