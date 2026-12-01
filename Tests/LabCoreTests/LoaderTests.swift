// LoaderTests.swift
//
// Every file in Fixtures/valid loads without errors; every file in
// Fixtures/invalid fails with the expected error. Small inline YAML covers
// decoding rules and defaults.

import Foundation
import Testing

@testable import LabCore

enum Fixtures {
    static func url(_ group: String) -> URL {
        Bundle.module.resourceURL!.appendingPathComponent("Fixtures/\(group)")
    }

    static func files(_ group: String) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url(group).path)) ?? []
        return names.filter { $0.hasSuffix(".yaml") }.sorted()
    }

    static func path(_ group: String, _ name: String) -> String {
        url(group).appendingPathComponent(name).path
    }
}

/// Decodes inline YAML, failing the test on a load error.
func decode(_ yaml: String) throws -> Lab {
    try LabLoader.decode(yaml)
}

/// Decoding error for inline YAML, or nil if it decoded.
func loadError(_ yaml: String) -> LoadError? {
    do {
        _ = try LabLoader.decode(yaml)
        return nil
    } catch {
        return error
    }
}

@Suite struct FixtureTests {
    @Test(arguments: Fixtures.files("valid"))
    func validFixtureHasNoErrors(_ name: String) throws {
        let loaded = try LabLoader.load(file: Fixtures.path("valid", name))
        let issues = Validator().validate(loaded.lab)
        #expect(issues.errors.isEmpty, "\(issues.errors)")
    }

    @Test func validFixturesExist() {
        #expect(Fixtures.files("valid").count >= 6)
    }

    @Test(arguments: [
        ("duplicate-node.yaml", "duplicate node name 'a'"),
        ("link-three-ends.yaml", "link has 3 ends"),
        ("overlapping-subnets.yaml", "overlaps 10.0.0.0/16"),
        ("unknown-switch.yaml", "unknown switch 'nope'"),
    ])
    func invalidFixtureFails(_ name: String, _ expected: String) throws {
        let loaded = try LabLoader.load(file: Fixtures.path("invalid", name))
        let errors = Validator().validate(loaded.lab).errors
        #expect(errors.contains { $0.message.contains(expected) }, "\(errors)")
    }

    @Test func everyInvalidFixtureIsCovered() {
        #expect(Fixtures.files("invalid").count == 4)
    }
}

@Suite struct DecodingTests {
    @Test func defaults() throws {
        let lab = try decode(
            """
            schemaVersion: 27
            name: t
            nodes:
              - name: a
                disks: [{ path: a.raw }]
                interfaces: [{ name: eth0, attach: switch/s }]
            switches:
              s: {}
            """
        )
        #expect(lab.state == nil)
        let node = lab.nodes[0]
        #expect(node.cpus == 1)
        #expect(node.memory == .gibibytes(1))
        #expect(node.displays == [Display(width: 1280, height: 800)])
        #expect(node.hasGraphics)
        #expect(node.disks[0].bus == .virtio)
        #expect(node.disks[0].sync == .full)
        #expect(node.interfaces[0].attach == .switch("s"))
        #expect(node.interfaces[0].isConnectedAtBoot)
        let sw = lab.switches["s"]!
        #expect(sw.mode == .host)
        #expect(sw.dhcp && sw.dnsProxy && sw.routerAdvertisement)
        #expect(sw.mtu == 1500)
    }

    @Test func emptyDisplaysMeansHeadless() throws {
        let lab = try decode(
            """
            schemaVersion: 27
            name: t
            nodes:
              - name: a
                disks: [{ path: a.raw }]
                displays: []
              - name: b
                disks: [{ path: b.raw }]
                displays: [{ width: 1920, height: 1080 }, { width: 800, height: 600 }]
            """
        )
        #expect(lab.nodes[0].displays.isEmpty)
        #expect(!lab.nodes[0].hasGraphics)
        #expect(lab.nodes[1].displays == [Display(width: 1920, height: 1080), Display(width: 800, height: 600)])
    }

    @Test func unknownKeyIsRejectedWithPath() {
        let error = loadError(
            """
            schemaVersion: 27
            name: t
            nodes:
              - name: a
                disks: [{ path: a.raw, sizee: 2GiB }]
            """
        )
        guard case .invalid(let path, let message) = error else {
            Testing.Issue.record("expected .invalid, got \(String(describing: error))")
            return
        }
        #expect(path == "nodes[0].disks[0].sizee")
        #expect(message.contains("unknown key 'sizee'"))
    }

    @Test func missingRequiredKey() {
        let error = loadError("schemaVersion: 27\nnodes: []\n")
        #expect(error == .invalid(path: "", message: "missing required key 'name'"))
    }

    @Test func badEnumValue() {
        let error = loadError(
            """
            schemaVersion: 27
            name: t
            nodes:
              - { name: a, disks: [{ bus: scsi, path: a.raw }] }
            """
        )
        guard case .invalid(let path, let message) = error else {
            Testing.Issue.record("expected .invalid")
            return
        }
        #expect(path == "nodes[0].disks[0].bus")
        #expect(message.contains("'scsi'"))
    }

    @Test func badAttach() {
        let error = loadError(
            """
            schemaVersion: 27
            name: t
            nodes:
              - { name: a, disks: [{ path: a.raw }], interfaces: [{ name: e, attach: net/x }] }
            """
        )
        guard case .invalid(let path, _) = error else {
            Testing.Issue.record("expected .invalid")
            return
        }
        #expect(path == "nodes[0].interfaces[0].attach")
    }

    @Test func syntaxError() {
        let error = loadError("schemaVersion: 27\nname: [unclosed\n")
        guard case .syntax = error else {
            Testing.Issue.record("expected .syntax, got \(String(reflecting: error))")
            return
        }
    }

    @Test func usbIdsAsNumberOrString() throws {
        let lab = try decode(
            """
            schemaVersion: 27
            name: t
            nodes:
              - name: a
                disks: [{ path: a.raw }]
                usb:
                  - { vendorId: 0x0403, productId: "0x6001" }
                  - { vendorId: 4176, productId: 1031 }
            """
        )
        #expect(lab.nodes[0].usb[0] == USBDevice(vendorId: 0x0403, productId: 0x6001))
        #expect(lab.nodes[0].usb[1].description == "1050:0407")
    }
}

@Suite struct ValueTests {
    @Test func byteSize() {
        #expect(ByteSize(parsing: "512MiB")?.bytes == 512 << 20)
        #expect(ByteSize(parsing: "2GiB") == .gibibytes(2))
        #expect(ByteSize(parsing: "4096B")?.description == "4KiB")
        #expect(ByteSize(parsing: "1.5GiB") == nil)
        #expect(ByteSize(parsing: "2GB") == nil)
        #expect(ByteSize(parsing: "GiB") == nil)
        #expect(ByteSize(parsing: "99999999999TiB") == nil)
    }

    @Test func mac() {
        let mac = MACAddress(parsing: "52:54:00:0A:00:01")
        #expect(mac?.description == "52:54:00:0a:00:01")
        #expect(mac?.isMulticast == false)
        #expect(MACAddress(parsing: "01:00:5e:00:00:01")?.isMulticast == true)
        #expect(MACAddress(parsing: "52:54:00:0a:00") == nil)
        #expect(MACAddress(parsing: "zz:54:00:0a:00:01") == nil)
    }

    @Test func ipv4Subnet() throws {
        let subnet = try #require(IPv4Subnet(parsing: "10.0.1.0/24"))
        #expect(subnet.firstHost.description == "10.0.1.1")
        #expect(subnet.broadcast.description == "10.0.1.255")
        #expect(subnet.contains(IPv4Address(parsing: "10.0.1.200")!))
        #expect(!subnet.contains(IPv4Address(parsing: "10.0.2.1")!))
        #expect(subnet.overlaps(IPv4Subnet(parsing: "10.0.0.0/16")!))
        #expect(!subnet.overlaps(IPv4Subnet(parsing: "10.0.2.0/24")!))
        #expect(IPv4Subnet(parsing: "10.0.1.5/24")?.hasHostBits == true)
        #expect(IPv4Subnet(parsing: "10.0.1.0/33") == nil)
        #expect(IPv4Address(parsing: "256.0.0.1") == nil)
    }

    @Test func ipv6() {
        #expect(IPv6Prefix(parsing: "fd00:10:1::/64")?.prefixLength == 64)
        #expect(IPv6Prefix(parsing: "fd00::zz/64") == nil)
        #expect(IPv6.isValidAddress("fd00::10"))
    }

    @Test func stableMAC() {
        let a = StableIdentifiers.mac(lab: "lab", node: "r1", interface: "eth0")
        let b = StableIdentifiers.mac(lab: "lab", node: "r1", interface: "eth0")
        let c = StableIdentifiers.mac(lab: "lab", node: "r1", interface: "eth1")
        #expect(a == b)
        #expect(a != c)
        #expect(a.bytes[0] == 0x02)
        #expect(!a.isMulticast)
    }

    @Test func stateDirectoryLayout() {
        let state = StateDirectory(root: URL(fileURLWithPath: "/tmp/lab/.lab-data"))
        let node = state.node("r1")
        #expect(state.controlSocket.path == "/tmp/lab/.lab-data/control.sock")
        #expect(node.efiVariables.path == "/tmp/lab/.lab-data/r1/efi-vars.fd")
        #expect(node.overlay(disk: 2).lastPathComponent == "disk2.overlay.asif")
        #expect(node.consoleLog(startedAt: Date()).lastPathComponent.hasPrefix("console-"))
    }
}
