// ImageReferenceTests.swift
//
// Catalog names (`vz image pull`), and the ~/.vz paths images live in.
// A node does not name a catalog image. It lists the files a pull wrote under disks.

import Foundation
import Testing

@testable import LabCore

@Suite struct ImageReferenceTests {
    @Test func parsesKindAndName() {
        #expect(ImageReference(parsing: "debian-13") == ImageReference(.disk, "debian-13"))
        #expect(ImageReference(parsing: "disk/ubuntu-24.04") == ImageReference(.disk, "ubuntu-24.04"))
        #expect(ImageReference(parsing: "iso/debian-13") == ImageReference(.iso, "debian-13"))
        #expect(ImageReference(parsing: "cdrom/debian-13") == nil)
        #expect(ImageReference(parsing: "ipsw/macos") == ImageReference(.ipsw, "macos"))
        #expect(ImageReference(parsing: "Debian") == nil)
        #expect(ImageReference(parsing: "") == nil)
        #expect(ImageReference(parsing: "-x") == nil)
        #expect(ImageReference(.iso, "debian-13").description == "iso/debian-13")
    }

    @Test func imageKeyIsRejected() {
        let error = loadError(
            """
            schemaVersion: 27
            name: images
            nodes:
              - { name: a, image: debian-13, disks: [{ path: a.raw }] }
            """
        )
        guard case .invalid(let path, let message) = error else {
            Testing.Issue.record("expected .invalid, got \(String(describing: error))")
            return
        }
        #expect(path == "nodes[0].image")
        #expect(message.contains("unknown key 'image'"))
    }

    @Test func platformKey() throws {
        let lab = try decode(
            """
            schemaVersion: 27
            name: mac
            nodes:
              - name: mac
                platform: apple
                disks: [{ path: macos-arm64.ipsw }, { path: macos.asif, size: 80GiB }]
              - name: linux
                disks: [{ path: a.raw }]
            """
        )
        #expect(lab.nodes[0].platform == "apple")
        #expect(lab.nodes[1].platform == Node.defaultPlatform)
        #expect(lab.nodes[0].disks[0].format == .ipsw)
        #expect(lab.nodes[0].disks[0].format?.isAttachable == false)
        #expect(lab.nodes[0].disks[1].format?.isAttachable == true)

        let issues = Validator().validate(lab)
        #expect(!issues.contains { $0.severity == .error }, "\(issues)")
    }

    @Test func macosKeyIsRejected() {
        let error = loadError(
            """
            schemaVersion: 27
            name: mac
            nodes:
              - { name: a, macos: {}, disks: [{ path: a.raw }] }
            """
        )
        guard case .invalid(let path, let message) = error else {
            Testing.Issue.record("expected .invalid, got \(String(describing: error))")
            return
        }
        #expect(path == "nodes[0].macos")
        #expect(message.contains("unknown key 'macos'"))
    }

    @Test func homePaths() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(DataHome.tildePath(home.appendingPathComponent(".lab-data/images/a.raw")) == "~/.lab-data/images/a.raw")
        #expect(DataHome.tildePath(URL(fileURLWithPath: "/opt/images/a.raw")) == "/opt/images/a.raw")
        #expect(StateDirectory.defaultRoot(lab: "lab1").path.hasSuffix("/state/lab1"))
    }
}
