// CompletionTests.swift
//
// Shell completion candidates: which lab file the command line names, and
// what it offers from that file, including nothing for a broken one.

import Foundation
import Testing

@testable import LabCore

@Suite struct LabCompletionTests {
    /// Writes `text` to a new file and returns its path.
    func labFile(_ text: String) throws -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("my lab.yaml")
        try text.write(to: file, atomically: true, encoding: .utf8)
        return file.path
    }

    let lab = """
        schemaVersion: 27
        name: demo
        nodes:
          - name: r1
            interfaces:
              - { name: eth0, attach: switch/lan }
              - { name: to-r2, attach: link/r1-r2 }
          - name: r2
            interfaces:
              - { name: to-r1, attach: link/r1-r2 }
        switches:
          lan: {}
        links:
          r1-r2: {}
          a-first: { mtu: 9000 }
        """

    @Test func labFileFromTheCommandLine() {
        #expect(LabCompletion.labFile(in: ["vz", "up", ""]) == "lab.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "-f", "a.yaml", ""]) == "a.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "--file", "a.yaml", ""]) == "a.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "--file=a.yaml", ""]) == "a.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "-f", "'my lab.yaml'"]) == "my lab.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "-f", "\"my lab.yaml\""]) == "my lab.yaml")
        #expect(LabCompletion.labFile(in: ["vz", "up", "-f", "my\\ lab.yaml"]) == "my lab.yaml")
        // After -- every word is a node name.
        #expect(LabCompletion.labFile(in: ["vz", "up", "--", "-f", "a.yaml"]) == "lab.yaml")
    }

    @Test func namesFromTheLabFile() throws {
        let path = try labFile(lab)
        let words = ["vz", "node", "console", "-f", path, ""]
        #expect(LabCompletion.nodes(in: words) == ["r1", "r2"])
        #expect(LabCompletion.links(in: words) == ["a-first", "r1-r2"])
        #expect(LabCompletion.ports(in: words) == ["r1/eth0", "r1/to-r2", "r2/to-r1"])
    }

    /// A lab being edited still completes what it can read.
    @Test func invalidLabStillCompletes() throws {
        let path = try labFile("name: x\nnodes:\n  - name: vm1\n    cpus: lots\n  - memory: 2GiB\n")
        #expect(LabCompletion.nodes(in: ["-f", path]) == ["vm1"])
        #expect(LabCompletion.links(in: ["-f", path]).isEmpty)
    }

    @Test func brokenOrMissingFileOffersNothing() throws {
        let broken = try labFile("nodes: [\n  - name: x\n")
        #expect(LabCompletion.nodes(in: ["-f", broken]).isEmpty)
        #expect(LabCompletion.ports(in: ["-f", broken]).isEmpty)
        let scalar = try labFile("just text")
        #expect(LabCompletion.nodes(in: ["-f", scalar]).isEmpty)
        #expect(LabCompletion.nodes(in: ["-f", "/nonexistent/lab.yaml"]).isEmpty)
    }

    @Test func examples() {
        let folders = ["01-single-vm", "14-ospf-triangle"]
        #expect(LabCompletion.examples(folders: folders, prefix: "") == folders)
        #expect(LabCompletion.examples(folders: folders, prefix: "1") == folders)
        #expect(LabCompletion.examples(folders: folders, prefix: "os") == ["single-vm", "ospf-triangle"])
    }

    @Test func imageKind() {
        #expect(LabCompletion.imageKind(in: ["vz", "image", "pull", "disk", ""]) == .disk)
        #expect(LabCompletion.imageKind(in: ["vz", "image", "pull", "iso", "deb"]) == .iso)
        #expect(LabCompletion.imageKind(in: ["vz", "image", "pull", "ipsw", ""]) == .ipsw)
        #expect(LabCompletion.imageKind(in: ["vz", "image", "pull", ""]) == .disk)
    }
}
