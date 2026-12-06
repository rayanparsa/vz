// UnpackerTests.swift
//
// qcow2 conversion against a small hand-built image, and the xz unpacker.
// The real Ubuntu image is checked against qemu-img by hand.

import Compression
import Foundation
import Testing

@testable import LabImages

@Suite struct QCOW2Tests {
    static let clusterBits = 12
    static let clusterSize = 1 << clusterBits
    /// Five full clusters and a partial last one.
    static let virtualSize = 5 * clusterSize + 100

    /// Guest clusters:
    ///   0 standard data            1 unallocated
    ///   2 zero flag (stale offset)  3 compressed, not sector aligned
    ///   4 allocated but all zeros  5 standard data, partial (100 bytes)
    static func makeImage(
        version: UInt32 = 3,
        incompatible: UInt64 = 0,
        compressionType: UInt8? = nil,
        backing: Bool = false
    )
        -> (image: Data, raw: Data)
    {
        let size = clusterSize
        let a = Data((0..<size).map { UInt8($0 % 251) })
        let c = Data((0..<size).map { UInt8(($0 / 64) % 7 + 1) })
        let d = Data((0..<size).map { UInt8(255 - $0 % 200) })
        let compressed = deflate(c)

        let l1Offset = 1 * size
        let l2Offset = 2 * size
        let aOffset = 3 * size
        let zeroOffset = 4 * size
        let compressedOffset = 5 * size + 100
        let dOffset = 7 * size

        var file = Data(count: 8 * size)
        func put64(_ value: UInt64, at offset: Int) {
            for i in 0..<8 { file[offset + i] = UInt8(truncatingIfNeeded: value >> UInt64(56 - 8 * i)) }
        }
        func put32(_ value: UInt32, at offset: Int) {
            for i in 0..<4 { file[offset + i] = UInt8(truncatingIfNeeded: value >> UInt32(24 - 8 * i)) }
        }

        put32(0x5146_49FB, at: 0)
        put32(version, at: 4)
        put64(backing ? 512 : 0, at: 8)
        put32(UInt32(clusterBits), at: 20)
        put64(UInt64(virtualSize), at: 24)
        put32(0, at: 32)
        put32(1, at: 36)
        put64(UInt64(l1Offset), at: 40)
        if version == 3 {
            put64(incompatible, at: 72)
            put32(4, at: 96)
            put32(compressionType == nil ? 104 : 112, at: 100)
            if let compressionType { file[104] = compressionType }
        }

        put64(UInt64(l2Offset) | (1 << 63), at: l1Offset)

        let x = UInt64(62 - (clusterBits - 8))
        let end = compressedOffset + compressed.count
        let extraSectors = UInt64((end - 1) / 512 - compressedOffset / 512)
        let entries: [UInt64] = [
            UInt64(aOffset) | (1 << 63),
            0,
            UInt64(aOffset) | 1,
            (1 << 62) | (extraSectors << x) | UInt64(compressedOffset),
            UInt64(zeroOffset),
            UInt64(dOffset),
        ]
        for (index, entry) in entries.enumerated() { put64(entry, at: l2Offset + index * 8) }

        file.replaceSubrange(aOffset..<aOffset + size, with: a)
        file.replaceSubrange(compressedOffset..<compressedOffset + compressed.count, with: compressed)
        file.replaceSubrange(dOffset..<dOffset + size, with: d)

        var raw = Data()
        raw.append(a)
        raw.append(Data(count: size))
        raw.append(Data(count: size))
        raw.append(c)
        raw.append(Data(count: size))
        raw.append(d.prefix(100))
        return (file, raw)
    }

    /// Raw DEFLATE, the way qemu writes compressed clusters.
    static func deflate(_ data: Data) -> Data {
        var out = [UInt8](repeating: 0, count: data.count * 2)
        let count = data.withUnsafeBytes { input in
            compression_encode_buffer(
                &out,
                out.count,
                input.bindMemory(to: UInt8.self).baseAddress!,
                data.count,
                nil,
                COMPRESSION_ZLIB
            )
        }
        precondition(count > 0)
        return Data(out.prefix(count))
    }

    static func temporary(_ name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(name)
    }

    @Test(arguments: [UInt32(2), 3])
    func convertsEveryClusterKind(version: UInt32) throws {
        let (image, expected) = Self.makeImage(version: version)
        let source = try Self.temporary("in.qcow2")
        let destination = source.deletingLastPathComponent().appendingPathComponent("out.raw")
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try image.write(to: source)

        #expect(QCOW2.isQCOW2(source))
        var reports: [(UInt64, UInt64)] = []
        try QCOW2.convert(source, to: destination) { reports.append(($0, $1)) }

        let raw = try Data(contentsOf: destination)
        #expect(raw.count == Self.virtualSize)
        #expect(raw == expected)
        #expect(reports.last?.0 == UInt64(Self.virtualSize))
        #expect(reports.last?.1 == UInt64(Self.virtualSize))
    }

    /// Some distributions ship raw disks as .xz. The Compression framework's LZMA
    /// encoder writes the same .xz container, so the test makes its own.
    @Test func unpacksSparseXZ() throws {
        // APFS keeps no holes in a file of 1 MiB or so; 32 MiB is large enough.
        var expected = Data(count: 32 << 20)
        expected.replaceSubrange(0..<5, with: Data("start".utf8))
        expected.replaceSubrange(700_000..<700_004, with: Data("data".utf8))
        expected[expected.count - 1] = 0x7f
        let capacity = expected.count + 4096
        var encoded = Data(count: capacity)
        let size = encoded.withUnsafeMutableBytes { out in
            expected.withUnsafeBytes { input in
                compression_encode_buffer(
                    out.bindMemory(to: UInt8.self).baseAddress!,
                    capacity,
                    input.bindMemory(to: UInt8.self).baseAddress!,
                    expected.count,
                    nil,
                    COMPRESSION_LZMA
                )
            }
        }
        try #require(size > 0)
        #expect(encoded.prefix(6) == Data([0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]))  // xz magic

        let source = try Self.temporary("disk.raw.xz")
        let destination = source.deletingLastPathComponent().appendingPathComponent("disk.raw")
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try encoded.prefix(size).write(to: source)

        var last: UInt64 = 0
        try XZToRaw().unpack(source, to: destination) { done, _ in last = done }
        #expect(try Data(contentsOf: destination) == expected)
        #expect(last == UInt64(expected.count))
        // Zero blocks are holes: three 64 KiB blocks of data, not 32 MiB.
        let allocated =
            try destination.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize ?? 0
        #expect(allocated < 4 << 20)

        try Data("not xz".utf8).write(to: source)
        #expect(throws: UnpackFailure.self) { try XZToRaw().unpack(source, to: destination) { _, _ in } }
    }

    /// OpenWrt ships .img.gz with a signature after the gzip stream: gzip exits 2
    /// ("trailing garbage ignored") and the disk must still come out whole.
    @Test func unpacksGzipWithTrailingData() throws {
        var expected = Data(count: 32 << 20)
        expected.replaceSubrange(0..<5, with: Data("start".utf8))
        expected[expected.count - 1] = 0x7f

        let source = try Self.temporary("disk.img")
        let folder = source.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try expected.write(to: source)
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = ["-n", source.path]
        try gzip.run()
        gzip.waitUntilExit()
        let compressed = folder.appendingPathComponent("disk.img.gz")
        let handle = try FileHandle(forWritingTo: compressed)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0x5a, count: 256))
        try handle.close()

        let destination = folder.appendingPathComponent("disk.raw")
        var last: UInt64 = 0
        try GzipToRaw().unpack(compressed, to: destination) { done, _ in last = done }
        #expect(try Data(contentsOf: destination) == expected)
        #expect(last == UInt64(expected.count))

        try Data("not gzip".utf8).write(to: compressed)
        #expect(throws: UnpackFailure.self) { try GzipToRaw().unpack(compressed, to: destination) { _, _ in } }
    }

    @Test func zlibCompressionTypeIsAccepted() throws {
        let (image, expected) = Self.makeImage(incompatible: 1 << 3, compressionType: 0)
        let source = try Self.temporary("in.qcow2")
        let destination = source.deletingLastPathComponent().appendingPathComponent("out.raw")
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try image.write(to: source)
        try QCOW2.convert(source, to: destination)
        #expect(try Data(contentsOf: destination) == expected)
    }

    @Test func refusesWhatItCannotConvert() throws {
        let cases: [(Data, QCOW2.Failure)] = [
            (
                Self.makeImage(backing: true).image,
                .unsupported("it has a backing file; convert the full chain with qemu-img first")
            ),
            (Self.makeImage(incompatible: 1 << 3, compressionType: 1).image, .unsupported("zstd compression")),
            (Self.makeImage(incompatible: 1 << 1).image, .corrupt("the image is marked corrupt")),
            (Self.makeImage(incompatible: 1 << 4).image, .unsupported("extended L2 entries")),
            (Data("not a disk image at all, just some text that is long enough".utf8) + Data(count: 64), .notQCOW2),
        ]
        for (bytes, failure) in cases {
            let source = try Self.temporary("in.qcow2")
            defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
            try bytes.write(to: source)
            #expect(throws: failure) {
                try QCOW2.convert(source, to: source.deletingLastPathComponent().appendingPathComponent("out.raw"))
            }
        }
    }

    @Test func truncatedImageIsCorrupt() throws {
        let image = Self.makeImage().image.prefix(3 * Self.clusterSize + 10)
        let source = try Self.temporary("in.qcow2")
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try image.write(to: source)
        #expect(throws: QCOW2.Failure.self) {
            try QCOW2.convert(source, to: source.deletingLastPathComponent().appendingPathComponent("out.raw"))
        }
    }
}
