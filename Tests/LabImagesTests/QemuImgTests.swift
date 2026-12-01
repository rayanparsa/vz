// QemuImgTests.swift
//
// The qemu-img conversion path of `vz image pull`. Skipped when qemu-img
// is not installed (brew install qemu).

import Foundation
import Synchronization
import Testing

@testable import LabImages

@Suite(.enabled(if: QCOW2ToRaw.qemuImgPath() != nil, "qemu-img is not installed"))
struct QemuImgTests {
    @Test func matchesBuiltInConverter() throws {
        let qemuImg = try #require(QCOW2ToRaw.qemuImgPath())
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-qemu-img-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 8 MiB raw with data at a few offsets, turned into a compressed qcow2.
        let source = dir.appendingPathComponent("source.raw")
        var bytes = Data(count: 8 << 20)
        for offset in [0, 70_000, 3 << 20, (8 << 20) - 512] {
            bytes.replaceSubrange(
                offset..<offset + 512,
                with: (0..<512).map { UInt8(truncatingIfNeeded: $0 &+ offset) }
            )
        }
        try bytes.write(to: source)
        let qcow2 = dir.appendingPathComponent("image.qcow2")
        let create = Process()
        create.executableURL = URL(fileURLWithPath: qemuImg)
        create.arguments = ["convert", "-q", "-c", "-f", "raw", "-O", "qcow2", source.path, qcow2.path]
        try create.run()
        create.waitUntilExit()
        #expect(create.terminationStatus == 0)

        let viaQemu = dir.appendingPathComponent("qemu.raw")
        let last = Mutex<(UInt64, UInt64?)>((0, nil))
        try QCOW2ToRaw.convertWithQemuImg(qemuImg, qcow2, to: viaQemu) { done, total in
            last.withLock { $0 = (done, total) }
        }
        let viaBuiltIn = dir.appendingPathComponent("builtin.raw")
        try QCOW2.convert(qcow2, to: viaBuiltIn)

        #expect(try Data(contentsOf: viaQemu) == bytes)
        #expect(try Data(contentsOf: viaBuiltIn) == bytes)
        let (done, total) = last.withLock { $0 }
        #expect(total == UInt64(bytes.count))
        #expect(done == UInt64(bytes.count))
    }

    @Test func reportsQemuImgFailure() throws {
        let qemuImg = try #require(QCOW2ToRaw.qemuImgPath())
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-qemu-img-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let notQcow2 = dir.appendingPathComponent("junk.qcow2")
        try Data(repeating: 7, count: 4096).write(to: notQcow2)

        #expect(throws: UnpackFailure.self) {
            try QCOW2ToRaw.convertWithQemuImg(qemuImg, notQcow2, to: dir.appendingPathComponent("out.raw")) { _, _ in }
        }
    }
}
