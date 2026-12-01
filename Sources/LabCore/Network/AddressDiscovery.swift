// AddressDiscovery.swift
//
// Finds the IPv4 address a guest actually uses on a switch. vmnet hands out
// addresses with macOS's DHCP server, which records leases in
// /var/db/dhcpd_leases.
//
// Sources, most reliable first:
//   reservation  macOS's DHCP server holds this NIC's reservation (/etc/bootptab),
//                so it hands out that address. It writes no lease for it, so an
//                older pool lease for the same MAC must not win.
//   lease        a DHCP lease whose client id is this MAC
//   hostname     the newest lease in the switch subnet with the node's hostname
//                (guests that send a DUID instead of their MAC, e.g. Debian)
//   reserved     the lab file reserves an address, the DHCP server does not
//                hold it, and no lease was found

import Foundation

public enum AddressSource: String, Codable, Sendable {
    case reservation, lease, hostname, reserved
}

/// One line of /etc/bootptab: a MAC the DHCP server always gives this address.
public struct ActiveReservation: Sendable, Equatable {
    public var mac: MACAddress
    public var ip: IPv4Address

    public init(mac: MACAddress, ip: IPv4Address) {
        self.mac = mac
        self.ip = ip
    }
}

public enum ActiveReservations {
    /// Where bootpd keeps the reservations vmnet asks for. Readable by anyone.
    public static let path = "/etc/bootptab"

    /// Parses bootptab: a `%` (or `%%`) line, then one machine per line:
    ///   client1 1 52:54:00:98:01:00 10.198.0.11
    /// (name, hardware type 1 = Ethernet, MAC, address, optional boot file).
    public static func parse(_ text: String) -> [ActiveReservation] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let fields = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard fields.count >= 4, !fields[0].hasPrefix("#"), !fields[0].hasPrefix("%"), fields[1] == "1",
                let mac = MACAddress(lenient: fields[2]), let ip = IPv4Address(parsing: fields[3])
            else { return nil }
            return ActiveReservation(mac: mac, ip: ip)
        }
    }
}

public struct DHCPLease: Sendable, Equatable {
    public var name: String?
    public var ip: IPv4Address
    /// Set when the client identifier is an Ethernet MAC ("1,52:54:0:0:1:1").
    public var mac: MACAddress?
    /// Lease end, seconds since 1970. Newer leases have larger values.
    public var expires: UInt64
}

public enum DHCPLeases {
    public static let path = "/var/db/dhcpd_leases"

    /// Parses the bootpd lease file format:
    ///   { name=vm1 ip_address=10.30.0.4 hw_address=1,52:54:0:0:1:1 ... lease=0x6b0a26a4 }
    public static func parse(_ text: String) -> [DHCPLease] {
        var leases: [DHCPLease] = []
        var fields: [String: String] = [:]
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "{" {
                fields = [:]
            } else if line == "}" {
                if let ipText = fields["ip_address"], let ip = IPv4Address(parsing: ipText) {
                    let expires =
                        fields["lease"].flatMap { UInt64($0.replacingOccurrences(of: "0x", with: ""), radix: 16) } ?? 0
                    leases.append(
                        DHCPLease(
                            name: fields["name"],
                            ip: ip,
                            mac: ethernetMAC(fields["hw_address"]),
                            expires: expires
                        )
                    )
                }
                fields = [:]
            } else if let equals = line.firstIndex(of: "=") {
                fields[String(line[..<equals])] = String(line[line.index(after: equals)...])
            }
        }
        return leases
    }

    /// "1,52:54:0:0:1:1" -> MAC. Other hardware types (e.g. "ff," DUIDs) -> nil.
    static func ethernetMAC(_ value: String?) -> MACAddress? {
        guard let value, value.hasPrefix("1,") else { return nil }
        return MACAddress(lenient: String(value.dropFirst(2)))
    }

    /// Best known address for a NIC, or nil when nothing is known.
    /// An active reservation wins, then a lease, then the lab file's reservation.
    /// The hostname is trusted only inside a known subnet, so another lab with
    /// the same node names does not match.
    public static func find(
        in leases: [DHCPLease],
        reservations: [ActiveReservation] = [],
        mac: MACAddress,
        hostname: String,
        subnet: IPv4Subnet?,
        reserved: IPv4Address?
    ) -> (ip: IPv4Address, source: AddressSource)? {
        func inSubnet(_ ip: IPv4Address) -> Bool { subnet?.contains(ip) ?? true }

        if let active = reservations.first(where: { $0.mac == mac && inSubnet($0.ip) }) {
            return (active.ip, .reservation)
        }
        let byMAC = leases.filter { $0.mac == mac && inSubnet($0.ip) }.max { $0.expires < $1.expires }
        if let lease = byMAC {
            return (lease.ip, .lease)
        }
        if subnet != nil {
            let byName = leases.filter { $0.mac == nil && $0.name == hostname && inSubnet($0.ip) }
                .max { $0.expires < $1.expires }
            if let lease = byName {
                return (lease.ip, .hostname)
            }
        }
        if let reserved {
            return (reserved, .reserved)
        }
        return nil
    }
}

extension MACAddress {
    /// Accepts the unpadded form macOS tools print: "52:54:0:0:1:1".
    public init?(lenient text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard (1...2).contains(part.count), let byte = UInt8(part, radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.init(bytes: bytes)
    }
}
