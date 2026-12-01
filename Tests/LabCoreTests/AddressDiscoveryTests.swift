// AddressDiscoveryTests.swift

import Foundation
import Testing

@testable import LabCore

@Suite struct AddressDiscoveryTests {
    static let leases = """
        {
        	name=vm1
        	ip_address=10.30.0.2
        	hw_address=ff,f1:f5:dd:7f:0:2:0:0:ab:11:38:cc
        	identifier=ff,f1:f5:dd:7f:0:2:0:0:ab:11:38:cc
        	lease=0x6b0a2638
        }
        {
        	name=vm1
        	ip_address=10.30.0.4
        	hw_address=ff,f1:f5:dd:7f:0:2:0:0:ab:11:d4:bc
        	identifier=ff,f1:f5:dd:7f:0:2:0:0:ab:11:d4:bc
        	lease=0x6b0a26a4
        }
        {
        	name=vm1
        	ip_address=10.77.0.9
        	hw_address=ff,aa
        	lease=0x6b0a3000
        }
        {
        	name=vm2
        	ip_address=10.30.0.12
        	hw_address=1,52:54:0:0:1:2
        	identifier=1,52:54:0:0:1:2
        	lease=0x6b0a26a4
        }
        """

    let mac1 = MACAddress(parsing: "52:54:00:00:01:01")!
    let mac2 = MACAddress(parsing: "52:54:00:00:01:02")!
    let subnet = IPv4Subnet(parsing: "10.30.0.0/24")!
    var leases: [DHCPLease] { DHCPLeases.parse(Self.leases) }

    @Test func parsesLeases() {
        #expect(leases.count == 4)
        #expect(leases[0].mac == nil)
        #expect(leases[3].mac == mac2)
        #expect(leases[1].expires > leases[0].expires)
    }

    @Test func leaseByMAC() {
        let found = DHCPLeases.find(in: leases, mac: mac2, hostname: "vm2", subnet: subnet, reserved: nil)
        #expect(found?.ip.description == "10.30.0.12")
        #expect(found?.source == .lease)
    }

    @Test func newestLeaseByHostnameInSubnet() {
        let found = DHCPLeases.find(
            in: leases,
            mac: mac1,
            hostname: "vm1",
            subnet: subnet,
            reserved: IPv4Address(parsing: "10.30.0.11")
        )
        #expect(found?.ip.description == "10.30.0.4")
        #expect(found?.source == .hostname)
    }

    @Test func noHostnameMatchWithoutSubnet() {
        let found = DHCPLeases.find(in: leases, mac: mac1, hostname: "vm1", subnet: nil, reserved: nil)
        #expect(found == nil)
    }

    @Test func fallsBackToReservation() {
        let found = DHCPLeases.find(
            in: leases,
            mac: mac1,
            hostname: "other",
            subnet: subnet,
            reserved: IPv4Address(parsing: "10.30.0.11")
        )
        #expect(found?.source == .reserved)
    }

    @Test func lenientMAC() {
        #expect(MACAddress(lenient: "52:54:0:0:1:1") == mac1)
        #expect(MACAddress(lenient: "52:54:0:0:1") == nil)
    }

    /// /etc/bootptab as vmnet writes it (seen on macOS 27).
    static let bootptab = """
        %
        client1 1 52:54:00:98:01:00 10.198.0.11
        client2 1 52:54:0:0:1:2 10.30.0.12 pxelinux.0
        # comment 1 52:54:00:00:00:09 10.30.0.99
        broken line
        """

    @Test func parsesBootptab() {
        let active = ActiveReservations.parse(Self.bootptab)
        #expect(active.map(\.ip.description) == ["10.198.0.11", "10.30.0.12"])
        #expect(active[0].mac == MACAddress(parsing: "52:54:00:98:01:00"))
        #expect(active[1].mac == mac2)
        #expect(ActiveReservations.parse("").isEmpty)
    }

    /// Issue #2: the guest moved from a pool address to its reservation. bootpd wrote no
    /// lease for the reservation, so the old pool lease is still in the file.
    @Test func anActiveReservationBeatsAStaleLease() {
        let stale = DHCPLeases.parse(
            """
            {
            	name=vm1
            	ip_address=10.101.0.2
            	hw_address=1,52:54:0:1:1:0
            	identifier=1,52:54:0:1:1:0
            	lease=0x6b0c847b
            }
            """
        )
        let mac = MACAddress(parsing: "52:54:00:01:01:00")!
        let subnet = IPv4Subnet(parsing: "10.101.0.0/24")!
        let reserved = IPv4Address(parsing: "10.101.0.11")!
        let active = [ActiveReservation(mac: mac, ip: reserved)]

        let found = DHCPLeases.find(
            in: stale,
            reservations: active,
            mac: mac,
            hostname: "vm1",
            subnet: subnet,
            reserved: reserved
        )
        #expect(found?.ip == reserved)
        #expect(found?.source == .reservation)

        // Issue #1: the reservation is gone from bootptab, so the pool lease is the truth.
        let dropped = DHCPLeases.find(
            in: stale,
            reservations: [],
            mac: mac,
            hostname: "vm1",
            subnet: subnet,
            reserved: reserved
        )
        #expect(dropped?.ip.description == "10.101.0.2")
        #expect(dropped?.source == .lease)
    }

    @Test func anActiveReservationOutsideTheSubnetIsIgnored() {
        let mac = MACAddress(parsing: "52:54:00:01:01:00")!
        let elsewhere = [ActiveReservation(mac: mac, ip: IPv4Address(parsing: "10.40.0.11")!)]
        let found = DHCPLeases.find(
            in: [],
            reservations: elsewhere,
            mac: mac,
            hostname: "vm1",
            subnet: IPv4Subnet(parsing: "10.101.0.0/24"),
            reserved: nil
        )
        #expect(found == nil)
    }
}
