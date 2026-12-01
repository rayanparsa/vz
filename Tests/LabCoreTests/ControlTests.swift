// ControlTests.swift
//
// The control socket speaks one JSON line per request and one per response.

import Foundation
import Testing

@testable import LabCore

@Suite struct ControlTests {
    @Test func requestRoundTrip() throws {
        let request = ControlRequest(op: "memory", node: "vm1", bytes: 2 << 30)
        let line = try ControlCodec.line(request)
        #expect(line.last == 0x0A)
        let decoded = try ControlCodec.decode(line.dropLast(), as: ControlRequest.self)
        #expect(decoded.id == request.id)
        #expect(decoded.op == "memory")
        #expect(decoded.node == "vm1")
        #expect(decoded.bytes == 2 << 30)
    }

    @Test func responseRoundTrip() throws {
        let report = NodeReport(
            name: "vm1",
            state: "running",
            cpus: 2,
            memory: "2GiB",
            interfaces: [
                InterfaceReport(
                    name: "eth0",
                    mac: "52:54:00:00:01:01",
                    attach: "switch/lan",
                    connected: true,
                    reservedIP: "10.77.0.11"
                )
            ]
        )
        let response = ControlResponse(
            id: "abc",
            ok: true,
            result: ControlResult(ready: true, pid: 42, nodes: [report], nodeNames: ["vm1"])
        )
        let line = try ControlCodec.line(response)
        let decoded = try ControlCodec.decode(line.dropLast(), as: ControlResponse.self)
        #expect(decoded == response)
    }
}

@Suite struct RegistryTests {
    static func temporary() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-registry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func listsRunningAndStoppedLabsUntilDestroy() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let liveState = root.appendingPathComponent("live", isDirectory: true)
        let stoppedState = root.appendingPathComponent("stopped", isDirectory: true)
        let goneState = root.appendingPathComponent("gone", isDirectory: true)
        for folder in [liveState, stoppedState] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        let pid = Int32(ProcessInfo.processInfo.processIdentifier)
        try LabProcess.writePID(pid, to: liveState.appendingPathComponent("lab.pid"))
        // A lab that stopped: its pid file is gone (or names a dead process).
        try LabProcess.writePID(Int32.max, to: stoppedState.appendingPathComponent("lab.pid"))

        // The test runner is not named vz; count any live pid as a lab process here.
        let registry = LabRegistry(
            root: root.appendingPathComponent("labs", isDirectory: true),
            states: root.appendingPathComponent("no-defaults", isDirectory: true),
            isLabProcess: { _ in true }
        )
        try registry.register(LabRecord(name: "live", file: "/a/lab.yaml", state: liveState.path, pid: pid))
        try registry.register(LabRecord(name: "stopped", file: "/b/lab.yaml", state: stoppedState.path, pid: 42))
        // A lab whose state directory was deleted by hand or by vz clean.
        try registry.register(LabRecord(name: "gone", file: "/c/lab.yaml", state: goneState.path, pid: 43))

        let labs = registry.list()
        #expect(labs.map(\.name) == ["live", "stopped"])
        #expect(labs[0].pid == pid && labs[0].isRunning)
        #expect(labs[1].pid == nil && labs[1].file == "/b/lab.yaml")
        #expect(registry.running().map(\.name) == ["live"])

        // vz destroy forgets a lab; stopping alone does not.
        registry.unregister(state: stoppedState.path)
        #expect(registry.list().map(\.name) == ["live"])
    }

    @Test func findsStateFoldersWithoutARecord() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let states = root.appendingPathComponent("state", isDirectory: true)
        try FileManager.default.createDirectory(
            at: states.appendingPathComponent("old-lab"),
            withIntermediateDirectories: true
        )
        let registry = LabRegistry(root: root.appendingPathComponent("labs", isDirectory: true), states: states)
        let labs = registry.list()
        #expect(labs.map(\.name) == ["old-lab"])
        #expect(labs[0].file == nil && !labs[0].isRunning)
    }

    @Test func aRecycledPidIsNotALab() throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let state = root.appendingPathComponent("lab", isDirectory: true)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: true)

        // A live pid that is not a vz process: what a crashed lab's pid can become.
        let pid = Int32(ProcessInfo.processInfo.processIdentifier)
        try LabProcess.writePID(pid, to: state.appendingPathComponent("lab.pid"))
        let registry = LabRegistry(
            root: root.appendingPathComponent("labs", isDirectory: true),
            states: root.appendingPathComponent("no-defaults", isDirectory: true)
        )
        try registry.register(LabRecord(name: "lab", file: "/lab.yaml", state: state.path, pid: pid))
        #expect(!LabProcess.runsOurBinary(pid))
        #expect(registry.list().map(\.isRunning) == [false])
        #expect(registry.running().isEmpty)
        #expect(LabProcess.running(StateDirectory(root: state)) == nil)
    }
}

@Suite struct StateDirectoryRuleTests {
    /// Loads a one-node lab with the given `state:` line from a temporary folder.
    func load(state: String?) throws -> (LoadedLab, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("lr-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stateLine = state.map { "state: \($0)\n" } ?? ""
        let file = folder.appendingPathComponent("lab.yaml")
        try "schemaVersion: 27\nname: t\n\(stateLine)nodes:\n  - { name: a, disks: [{ path: a.raw }] }\n"
            .write(to: file, atomically: true, encoding: .utf8)
        return (try LabLoader.load(file: file.path), folder)
    }

    @Test func stateMustNotHoldTheLabFile() throws {
        // A bare ~ is YAML null (no state:), so the home folder is quoted.
        for state in [".", "..", "'~'"] {
            let (loaded, folder) = try load(state: state)
            defer { try? FileManager.default.removeItem(at: folder) }
            let issues = LabFolderRules.issues(for: loaded)
            #expect(
                issues.contains { $0.path == "state" && $0.message.contains("\(Product.name) destroy deletes it") },
                "state: \(state)"
            )
        }
        let (fine, folder) = try load(state: ".lab-data-state")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(LabFolderRules.issues(for: fine).isEmpty)
    }

    @Test func socketPathMustFit() throws {
        let long = "/" + String(repeating: "d", count: 120)
        let (loaded, folder) = try load(state: long)
        defer { try? FileManager.default.removeItem(at: folder) }
        let issues = LabFolderRules.issues(for: loaded)
        #expect(issues.contains { $0.message.contains("too long for its control socket") })
    }
}
