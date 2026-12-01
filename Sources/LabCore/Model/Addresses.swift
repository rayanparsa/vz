// Addresses.swift
//
// MAC addresses, IPv4 addresses and subnets, IPv6 prefixes.

import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

// MARK: - MAC

public struct MACAddress: Sendable, Hashable, CustomStringConvertible {
    public let bytes: [UInt8]

    public init?(bytes: [UInt8]) {
        guard bytes.count == 6 else { return nil }
        self.bytes = bytes
    }

    /// Parses "52:54:00:0a:00:01" (case-insensitive).
    public init?(parsing text: String) {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2, let byte = UInt8(part, radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.bytes = bytes
    }

    /// Group (multicast or broadcast) addresses cannot be used by a NIC.
    public var isMulticast: Bool { bytes[0] & 0x01 != 0 }

    public var description: String {
        bytes.map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined(separator: ":")
    }
}

extension MACAddress: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let mac = MACAddress(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not a MAC address, expected e.g. 52:54:00:0a:00:01")
        }
        self = mac
    }
}

// MARK: - IPv4

public struct IPv4Address: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let value: UInt32

    public init(_ value: UInt32) {
        self.value = value
    }

    /// Parses dotted-quad notation, e.g. 10.0.1.10.
    public init?(parsing text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy(\.isASCIIDigit),
                let octet = UInt32(part), octet <= 255
            else { return nil }
            value = value << 8 | octet
        }
        self.value = value
    }

    public var description: String {
        (0..<4).reversed().map { String((value >> (UInt32($0) * 8)) & 0xff) }.joined(separator: ".")
    }

    public static func < (lhs: IPv4Address, rhs: IPv4Address) -> Bool { lhs.value < rhs.value }
}

extension IPv4Address: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let address = IPv4Address(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not an IPv4 address")
        }
        self = address
    }
}

public struct IPv4Subnet: Sendable, Hashable, CustomStringConvertible {
    /// The address as written. May have host bits set.
    public let address: IPv4Address
    public let prefixLength: Int

    public init?(address: IPv4Address, prefixLength: Int) {
        guard (0...32).contains(prefixLength) else { return nil }
        self.address = address
        self.prefixLength = prefixLength
    }

    /// Parses CIDR notation, e.g. 10.0.1.0/24.
    public init?(parsing text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let address = IPv4Address(parsing: String(parts[0])),
            parts[1].allSatisfy(\.isASCIIDigit), let length = Int(parts[1])
        else { return nil }
        self.init(address: address, prefixLength: length)
    }

    public var mask: UInt32 { prefixLength == 0 ? 0 : UInt32.max << (32 - UInt32(prefixLength)) }
    public var network: IPv4Address { IPv4Address(address.value & mask) }
    public var broadcast: IPv4Address { IPv4Address(network.value | ~mask) }

    /// First usable address. vmnet gives it to the Mac.
    public var firstHost: IPv4Address { IPv4Address(network.value &+ 1) }

    /// True when the written address is not the network address.
    public var hasHostBits: Bool { address.value & ~mask != 0 }

    public func contains(_ ip: IPv4Address) -> Bool { ip.value & mask == network.value }

    public func overlaps(_ other: IPv4Subnet) -> Bool {
        let shorter = prefixLength <= other.prefixLength ? self : other
        let longer = prefixLength <= other.prefixLength ? other : self
        return shorter.contains(longer.network)
    }

    public var description: String { "\(network)/\(prefixLength)" }
}

extension IPv4Subnet: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let subnet = IPv4Subnet(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not an IPv4 subnet, expected e.g. 10.0.1.0/24")
        }
        self = subnet
    }
}

// MARK: - IPv6

public enum IPv6 {
    /// True when `text` is a valid IPv6 address (no prefix).
    public static func isValidAddress(_ text: String) -> Bool {
        var storage = in6_addr()
        return text.withCString { inet_pton(AF_INET6, $0, &storage) } == 1
    }
}

public struct IPv6Prefix: Sendable, Hashable, CustomStringConvertible {
    public let address: String
    public let prefixLength: Int

    /// Parses e.g. fd00:10:1::/64.
    public init?(parsing text: String) {
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, IPv6.isValidAddress(String(parts[0])),
            parts[1].allSatisfy(\.isASCIIDigit), let length = Int(parts[1]), (0...128).contains(length)
        else { return nil }
        self.address = String(parts[0])
        self.prefixLength = length
    }

    public var description: String { "\(address)/\(prefixLength)" }
}

extension IPv6Prefix: Decodable {
    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let prefix = IPv6Prefix(parsing: text) else {
            throw invalidValue(decoder, "'\(text)' is not an IPv6 prefix, expected e.g. fd00:10:1::/64")
        }
        self = prefix
    }
}
