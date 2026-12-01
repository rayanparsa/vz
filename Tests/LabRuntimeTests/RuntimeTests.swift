// RuntimeTests.swift
//
// Needs macOS 27 and a signed test binary. Builds configurations from fixtures
// and calls validate() on them without starting VMs.

import Foundation
import Testing

@testable import LabRuntime

@Suite struct RuntimeTests {
    /// The stack is rebuilt from the base every time. Opening an overlay file
    /// by itself is an empty disk, so the virtual size has to come from the base.
    @Test func diskImageKitStack() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-disk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let base = root.appendingPathComponent("base.raw")
        let overlay = root.appendingPathComponent("disk0.overlay.asif")
        let cache = root.appendingPathComponent("disk0.cache.asif")
        FileManager.default.createFile(atPath: base.path, contents: nil)
        let handle = try FileHandle(forWritingTo: base)
        try handle.truncate(atOffset: 8 << 20)
        try handle.close()

        let stacked = try DiskBuilder.openStack(base: base, overlay: overlay, cache: cache, readOnly: false)
        #expect(FileManager.default.fileExists(atPath: overlay.path))
        #expect(FileManager.default.fileExists(atPath: cache.path))
        #expect(stacked.format == .stack)
        #expect(stacked.size == 8 << 20)

        let again = try DiskBuilder.openStack(base: base, overlay: overlay, cache: cache, readOnly: false)
        #expect(again.format == .stack)
        #expect(again.size == 8 << 20)
    }
}
