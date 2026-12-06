// RuntimeTests.swift
//
// Needs macOS 27 and a signed test binary. Builds configurations from fixtures
// and calls validate() on them without starting VMs.

import Foundation
import LabCore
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

        // Without a size, the guest sees the default size, not the 8MiB base.
        let stacked = try DiskBuilder.openStack(base: base, overlay: overlay, cache: cache, readOnly: false)
        #expect(FileManager.default.fileExists(atPath: overlay.path))
        #expect(FileManager.default.fileExists(atPath: cache.path))
        #expect(stacked.format == .stack)
        #expect(stacked.size == Disk.defaultOverlaySize.bytes)

        let again = try DiskBuilder.openStack(base: base, overlay: overlay, cache: cache, readOnly: false)
        #expect(again.format == .stack)
        #expect(again.size == Disk.defaultOverlaySize.bytes)

        // An explicit size grows the overlay; a smaller one is refused.
        let grown = try DiskBuilder.openStack(
            base: base,
            overlay: overlay,
            cache: cache,
            readOnly: false,
            size: .gibibytes(32)
        )
        #expect(grown.size == ByteSize.gibibytes(32).bytes)
        #expect(throws: RuntimeError.self) {
            try DiskBuilder.openStack(base: base, overlay: overlay, cache: cache, readOnly: false, size: .gibibytes(24))
        }
    }

    @Test func macOSTitle() {
        #expect(MacRestoreImages.title(version: "27.2.1", major: 27) == "macOS 27.2.1 Golden Gate")
        #expect(MacRestoreImages.title(version: "40.0", major: 40) == "macOS 40.0")
    }

    @Test func displayWindowKeepsTheGuestShape() {
        let screen = CGSize(width: 1512, height: 945)
        let fullHD = DisplayHost.windowSize(for: Display(width: 1920, height: 1080), fitting: screen)
        #expect(fullHD == CGSize(width: 1361, height: 765))
        let small = DisplayHost.windowSize(for: Display(width: 1024, height: 768), fitting: screen)
        #expect(small == CGSize(width: 1024, height: 768))
    }
}
