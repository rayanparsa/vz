// ValidatorTests.swift
//
// One test per semantic rule, using small inline labs.

import Foundation
import Testing

@testable import LabCore

/// Validates inline YAML and returns all issues.
func issues(_ yaml: String) throws -> [ValidationIssue] {
    Validator().validate(try LabLoader.decode(yaml))
}

/// Builds a lab file with the given nodes/links/switches sections.
func lab(_ body: String) -> String {
    "schemaVersion: 27\nname: t\n" + body
}

func hasError(_ issues: [ValidationIssue], _ text: String, at path: String? = nil) -> Bool {
    issues.errors.contains { $0.message.contains(text) && (path == nil || $0.path == path) }
}

func hasWarning(_ issues: [ValidationIssue], _ text: String) -> Bool {
    issues.warnings.contains { $0.message.contains(text) }
}

@Suite struct ValidatorTests {
    @Test func cleanLabHasNoIssues() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - { name: a, disks: [{ path: a.raw }], interfaces: [{ name: e0, attach: link/l }, { name: e1, attach: switch/s }] }
                  - { name: b, disks: [{ path: b.raw }], interfaces: [{ name: e0, attach: link/l }] }
                links: { l: {} }
                switches: { s: { ipv4Subnet: 10.0.0.0/24 } }
                """
            )
        )
        #expect(result.isEmpty, "\(result)")
    }

    @Test func restoreImagesAreInstallerMedia() throws {
        let sized = try issues(
            lab(
                """
                nodes:
                  - { name: mac, platform: apple, disks: [{ path: m.ipsw, size: 1GiB }, { path: m.asif, size: 80GiB }] }
                """
            )
        )
        #expect(hasError(sized, "a restore image cannot be created; remove size", at: "nodes[0].disks[0].size"))

        let layered = try issues(
            lab(
                """
                nodes:
                  - { name: mac, platform: apple, disks: [{ path: m.ipsw, overlay: true }, { path: m.asif, size: 80GiB }] }
                """
            )
        )
        #expect(hasError(layered, "a restore image is installer media", at: "nodes[0].disks[0].overlay"))

        let unknown = try issues(lab("nodes:\n  - { name: a, disks: [{ path: a.qcow2 }] }"))
        #expect(hasError(unknown, "use .asif, .raw, .img, .iso or .ipsw"))
    }

    @Test func names() throws {
        let result = try issues(
            """
            schemaVersion: 27
            name: Bad_Lab
            nodes:
              - { name: 1node, disks: [{ path: a.raw }], interfaces: [{ name: "0eth", attach: switch/s }] }
            switches: { S: {} }
            """
        )
        #expect(hasError(result, "invalid lab name", at: "name"))
        #expect(hasError(result, "invalid node name", at: "nodes[0].name"))
        #expect(hasError(result, "invalid interface name"))
        #expect(hasError(result, "invalid switch name", at: "switches.S"))
    }

    @Test func schemaVersion() throws {
        let result = try issues("schemaVersion: 2\nname: t\nnodes: []\n")
        #expect(hasError(result, "unsupported schemaVersion 2"))
    }

    @Test func oldSchemaVersionIsRejected() throws {
        let result = try issues("schemaVersion: 1\nname: t\nnodes: []\n")
        #expect(hasError(result, "unsupported schemaVersion 1"))
    }

    @Test func diskSource() throws {
        let result = try issues(
            lab(
                """
                storages: { st: { path: s.asif, size: 1GiB } }
                nodes:
                  - name: a
                    disks:
                      - { bus: virtio }
                      - { path: a.raw, storage: st }
                      - { storage: missing }
                      - { storage: st, size: 2GiB }
                      - { path: a.vmdk }
                """
            )
        )
        #expect(hasError(result, "set either path or storage", at: "nodes[0].disks[0]"))
        #expect(hasError(result, "not both", at: "nodes[0].disks[1]"))
        #expect(hasError(result, "unknown storage 'missing'"))
        #expect(hasError(result, "size belongs to the storage"))
        #expect(hasError(result, "unknown disk format"))
    }

    @Test func diskFlags() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks:
                      - { path: a.raw, cache: true }
                      - { path: b.raw, connected: false }
                      - { bus: usb, path: c.iso, size: 1GiB }
                """
            )
        )
        #expect(hasError(result, "cache needs overlay"))
        #expect(hasError(result, "only USB disks"))
        #expect(hasError(result, "ISO image cannot be created"))
        #expect(hasWarning(result, "ISO images are always attached read-only"))
    }

    @Test func noDisks() throws {
        let result = try issues(lab("nodes:\n  - { name: a, disks: [] }\n"))
        #expect(hasError(result, "at least one disk"))
    }

    @Test func resources() throws {
        let result = try issues(lab("nodes:\n  - { name: a, cpus: 0, memory: 1000KiB, disks: [{ path: a.raw }] }\n"))
        #expect(hasError(result, "at least 1", at: "nodes[0].cpus"))
        #expect(hasError(result, "multiple of 1MiB", at: "nodes[0].memory"))
    }

    @Test func sharesAndDisplays() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    clipboard: true
                    displays: []
                    shares:
                      - { tag: x, path: ./x }
                      - { tag: x, path: ./y }
                      - { tag: rosetta, path: ./z }
                  - name: b
                    disks: [{ path: b.raw }]
                    displays: [{ width: 100, height: 600 }]
                """
            )
        )
        #expect(hasError(result, "clipboard needs at least one display", at: "nodes[0].clipboard"))
        #expect(hasError(result, "duplicate tag 'x'"))
        #expect(hasError(result, "tag 'rosetta' is reserved"))
        #expect(hasError(result, "must be in 320...8192", at: "nodes[1].displays[0].width"))
    }

    @Test func interfaces() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces:
                      - { name: e0, attach: switch/s, mac: "01:00:00:00:00:01" }
                      - { name: e0, attach: link/nope }
                      - { name: e2, connected: false }
                  - name: b
                    disks: [{ path: b.raw }]
                    interfaces:
                      - { name: e0, attach: switch/s, mac: "01:00:00:00:00:01" }
                switches: { s: {} }
                """
            )
        )
        #expect(hasError(result, "multicast"))
        #expect(hasError(result, "duplicate interface name 'e0'"))
        #expect(hasError(result, "unknown link 'nope'"))
        #expect(hasError(result, "free interface"))
        #expect(hasError(result, "already used by a/e0"))
    }

    @Test func links() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces:
                      - { name: e0, attach: link/one }
                      - { name: e1, attach: link/loop }
                      - { name: e2, attach: link/loop }
                links:
                  one: {}
                  loop: {}
                  unused: { mtu: 100 }
                """
            )
        )
        #expect(hasError(result, "only one end", at: "links.one"))
        #expect(hasError(result, "both ends are on node 'a'", at: "links.loop"))
        #expect(hasError(result, "must be in 1280...65535", at: "links.unused.mtu"))
        #expect(hasWarning(result, "not used by any interface"))
    }

    @Test func switchModeRules() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces: [{ name: e0, attach: switch/s, mac: "52:54:00:00:00:01" }]
                switches:
                  s:
                    ipv4Subnet: 10.0.0.0/24
                    dhcp: false
                    dhcpReservations: [{ mac: "52:54:00:00:00:01", ipv4: 10.0.0.10 }]
                    portForwarding: [{ protocol: tcp, hostPort: 22, address: 10.0.0.10, guestPort: 22 }]
                """
            )
        )
        #expect(hasError(result, "reservations need dhcp: true"))
        #expect(hasError(result, "port forwarding needs NAT"))
    }

    @Test func reservations() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces: [{ name: e0, attach: switch/s, mac: "52:54:00:00:00:01" }]
                switches:
                  s:
                    nat4: true
                    ipv4Subnet: 10.0.0.0/24
                    dhcpReservations:
                      - { mac: "52:54:00:00:00:01", ipv4: 10.0.0.1 }
                      - { mac: "52:54:00:00:00:02", ipv4: 10.0.1.5 }
                      - { mac: "52:54:00:00:00:01", ipv4: 10.0.0.1 }
                """
            )
        )
        #expect(hasError(result, "Mac's address"))
        #expect(hasError(result, "no interface on switch 's' has MAC 52:54:00:00:00:02"))
        #expect(hasError(result, "outside 10.0.0.0/24"))
        #expect(hasError(result, "already reserved"))
    }

    @Test func portForwarding() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces:
                      - { name: e0, attach: switch/s1 }
                      - { name: e1, attach: switch/s2 }
                switches:
                  s1:
                    nat4: true
                    ipv4Subnet: 10.0.0.0/24
                    portForwarding:
                      - { protocol: tcp, hostPort: 2222, address: 10.0.0.10, guestPort: 22 }
                      - { protocol: tcp, hostPort: 70000, address: 10.0.9.9, guestPort: 22 }
                      - { protocol: tcp, hostPort: 8080, address: "fd00::10", guestPort: 80 }
                  s2:
                    nat4: true
                    ipv4Subnet: 10.0.1.0/24
                    portForwarding:
                      - { protocol: tcp, hostPort: 2222, address: 10.0.1.10, guestPort: 22 }
                """
            )
        )
        #expect(hasWarning(result, "has no DHCP reservation"))
        #expect(hasError(result, "must be in 1...65535"))
        #expect(hasError(result, "outside 10.0.0.0/24"))
        #expect(hasError(result, "IPv6 forwarding needs nat6"))
        #expect(hasError(result, "already forwarded"))
    }

    @Test func subnets() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces: [{ name: e0, attach: switch/s1 }, { name: e1, attach: switch/s2 }, { name: e2, attach: switch/s3 }]
                switches:
                  s1: { ipv4Subnet: 10.0.0.0/16 }
                  s2: { ipv4Subnet: 10.0.5.0/24 }
                  s3: { ipv4Subnet: 10.1.0.5/31 }
                """
            )
        )
        #expect(hasError(result, "overlaps 10.0.0.0/16"))
        #expect(hasError(result, "too small"))
        #expect(hasWarning(result, "host bits set"))
    }

    @Test func sharedWritableDisks() throws {
        let result = try issues(
            lab(
                """
                storages: { data: { path: d.asif, size: 1GiB } }
                nodes:
                  - { name: a, disks: [{ path: base.raw }, { storage: data }] }
                  - { name: b, disks: [{ path: base.raw, overlay: true }, { storage: data }] }
                """
            )
        )
        #expect(hasWarning(result, "writable storage is used by 'a', 'b'"))
        #expect(hasWarning(result, "'base.raw' is written by 'a' and also used by 'a', 'b'"))
    }

    @Test func vmnetLimits() throws {
        let nics = (0..<5).map { "{ name: e\($0), attach: switch/s\($0) }" }.joined(separator: ", ")
        let switches = (0..<5).map { "s\($0): {}" }.joined(separator: ", ")
        let result = try issues(
            lab("nodes:\n  - { name: a, disks: [{ path: a.raw }], interfaces: [\(nics)] }\nswitches: { \(switches) }\n")
        )
        #expect(hasWarning(result, "limit of 4 per VM"))
        #expect(result.errors.isEmpty, "\(result.errors)")
    }

    @Test func nestedVirtualizationOnThisMac() throws {
        let decoded = try LabLoader.decode(
            lab(
                """
                nodes:
                  - { name: a, nestedVirtualization: true, disks: [{ path: a.raw }] }
                """
            )
        )
        let unsupported = Validator().validate(decoded, host: HostCapabilities(nestedVirtualization: false))
        #expect(hasWarning(unsupported, "does not support nested virtualization"))
        let supported = Validator().validate(decoded, host: HostCapabilities(nestedVirtualization: true))
        #expect(!hasWarning(supported, "nested virtualization"))
    }

    @Test func linkEndsDisagreeOnConnected() throws {
        let result = try issues(
            lab(
                """
                nodes:
                  - name: a
                    disks: [{ path: a.raw }]
                    interfaces: [{ name: e0, attach: link/l, connected: true }]
                  - name: b
                    disks: [{ path: b.raw }]
                    interfaces: [{ name: e0, attach: link/l, connected: false }]
                links: { l: {} }
                """
            )
        )
        #expect(hasWarning(result, "ends disagree"))
        #expect(result.errors.isEmpty, "\(result.errors)")
    }
}
