// StableIdentifiers.swift
//
// Deterministic MAC addresses and cloud-init instance-id from lab, node and
// interface names. The same names always give the same values, on every Mac.

import Foundation

public enum StableIdentifiers {
    /// Locally administered, unicast MAC: 02:xx:xx:xx:xx:xx.
    public static func mac(lab: String, node: String, interface: String) -> MACAddress {
        let hash = fnv1a64("\(lab)/\(node)/\(interface)")
        let bytes: [UInt8] = [0x02] + (0..<5).map { UInt8(truncatingIfNeeded: hash >> (UInt64($0) * 8)) }
        return MACAddress(bytes: bytes)!
    }

    /// MAC actually used for an interface: the written one, or a derived one.
    public static func effectiveMAC(lab: String, node: String, interface: Interface) -> MACAddress {
        interface.mac ?? mac(lab: lab, node: node, interface: interface.name)
    }

    /// cloud-init instance-id. Stays the same until the node is reset.
    public static func instanceID(lab: String, node: String) -> String {
        "\(lab)-\(node)"
    }

    /// FNV-1a, 64 bit. Small, stable across platforms and Swift versions,
    /// unlike Hasher which is seeded per process.
    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}
