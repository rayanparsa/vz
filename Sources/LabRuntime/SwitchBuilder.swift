// SwitchBuilder.swift
//
// Switch -> vmnet_network_ref via vmnet_network_configuration_*.

import Foundation
import LabCore
import vmnet

enum SwitchBuilder {
    /// Creates the vmnet network for one switch. The network lives as long as
    /// the returned reference and only inside this process.
    static func makeNetwork(name: String, _ sw: Switch) throws -> vmnet_network_ref {
        var status: vmnet_return_t = .VMNET_SUCCESS
        let mode: vmnet_mode_t = sw.mode == .shared ? .VMNET_SHARED_MODE : .VMNET_HOST_MODE
        guard let config = vmnet_network_configuration_create(mode, &status) else {
            throw RuntimeError.vmnet("configuration for switch '\(name)'", status: status.rawValue)
        }

        if sw.mode == .shared {
            if !sw.nat4 { vmnet_network_configuration_disable_nat44(config) }
            if !sw.nat6 { vmnet_network_configuration_disable_nat66(config) }
        }
        if !sw.dhcp { vmnet_network_configuration_disable_dhcp(config) }
        if !sw.dnsProxy { vmnet_network_configuration_disable_dns_proxy(config) }
        if !sw.routerAdvertisement { vmnet_network_configuration_disable_router_advertisement(config) }

        try check(vmnet_network_configuration_set_mtu(config, UInt32(sw.mtu)), "mtu of switch '\(name)'")

        if let subnet = sw.ipv4Subnet {
            var address = in_addr(s_addr: subnet.firstHost.value.bigEndian)
            var mask = in_addr(s_addr: subnet.mask.bigEndian)
            try check(
                vmnet_network_configuration_set_ipv4_subnet(config, &address, &mask),
                "ipv4Subnet \(subnet) of switch '\(name)'"
            )
        }

        if let prefix = sw.ipv6Prefix {
            var address = in6_addr()
            guard inet_pton(AF_INET6, prefix.address, &address) == 1 else {
                throw RuntimeError.io("invalid IPv6 prefix \(prefix)")
            }
            try check(
                vmnet_network_configuration_set_ipv6_prefix(config, &address, UInt8(prefix.prefixLength)),
                "ipv6Prefix \(prefix) of switch '\(name)'"
            )
        }

        for reservation in sw.dhcpReservations {
            var mac = ether_addr_t(octet: tuple(reservation.mac.bytes))
            var ip = in_addr(s_addr: reservation.ipv4.value.bigEndian)
            try check(
                vmnet_network_configuration_add_dhcp_reservation(config, &mac, &ip),
                "DHCP reservation \(reservation.mac) -> \(reservation.ipv4) on switch '\(name)'"
            )
        }

        for rule in sw.portForwarding {
            try addPortForwarding(config, rule, switchName: name)
        }

        guard let network = vmnet_network_create(config, &status) else {
            throw RuntimeError.vmnet("creating switch '\(name)'", status: status.rawValue)
        }
        return network
    }

    static func addPortForwarding(_ config: vmnet_network_configuration_ref, _ rule: PortForward, switchName: String)
        throws
    {
        let proto = UInt8(rule.protocol == .tcp ? IPPROTO_TCP : IPPROTO_UDP)
        let what = "port forwarding \(rule.hostPort) -> \(rule.address):\(rule.guestPort) on switch '\(switchName)'"
        switch rule.resolvedFamily {
        case .ipv4:
            guard let ip = IPv4Address(parsing: rule.address) else {
                throw RuntimeError.io("invalid address in \(what)")
            }
            var address = in_addr(s_addr: ip.value.bigEndian)
            // Parameter order is guest port, then host port. The header comment lists
            // them the other way round; the signature is what the call uses.
            // Both ports are host byte order.
            try check(
                vmnet_network_configuration_add_port_forwarding_rule(
                    config,
                    proto,
                    sa_family_t(AF_INET),
                    UInt16(rule.guestPort),
                    UInt16(rule.hostPort),
                    &address
                ),
                what
            )
        case .ipv6:
            var address = in6_addr()
            guard inet_pton(AF_INET6, rule.address, &address) == 1 else {
                throw RuntimeError.io("invalid address in \(what)")
            }
            try check(
                vmnet_network_configuration_add_port_forwarding_rule(
                    config,
                    proto,
                    sa_family_t(AF_INET6),
                    UInt16(rule.guestPort),
                    UInt16(rule.hostPort),
                    &address
                ),
                what
            )
        }
    }

    static func check(_ status: vmnet_return_t, _ what: String) throws {
        guard status == .VMNET_SUCCESS else {
            throw RuntimeError.vmnet(what, status: status.rawValue)
        }
    }

    static func tuple(_ bytes: [UInt8]) -> (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) {
        (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5])
    }
}
