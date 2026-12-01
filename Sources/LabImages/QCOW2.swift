// QCOW2.swift
//
// qcow2 -> sparse raw, without qemu-img. Ubuntu publishes its arm64 cloud
// disk only as qcow2, and Virtualization cannot open qcow2.
//
// Format: https://gitlab.com/qemu-project/qemu/-/blob/master/docs/interop/qcow2.rst
// Supported: versions 2 and 3, standard L2 entries, zero clusters, and
// zlib-compressed clusters. Refused with a clear error: backing files,
// encryption, external data files, extended L2 entries, zstd compression.
// Snapshots are ignored; the active image is converted.
//
// The raw file is created at the full virtual size and only clusters that
// hold non-zero data are written, so on APFS it takes no more space than the
// data it holds.

import Compression
import Darwin
import Foundation

public enum QCOW2 {
    public struct Header: Equatable, Sendable {
        public var version: UInt32
        public var clusterBits: Int
        public var virtualSize: UInt64
        public var l1Size: Int
        public var l1Offset: UInt64

        public var clusterSize: Int { 1 << clusterBits }
    }

    public enum Failure: Error, Equatable, CustomStringConvertible, LocalizedError {
        case notQCOW2
        case unsupported(String)
        case corrupt(String)
        case io(String)

        public var description: String {
            switch self {
            case .notQCOW2: "not a qcow2 image"
            case .unsupported(let what): "unsupported qcow2 image: \(what)"
            case .corrupt(let what): "corrupt qcow2 image: \(what)"
            case .io(let what): what
            }
        }

        public var errorDescription: String? { description }
    }

    static let magic: UInt32 = 0x5146_49FB  // "QFI\xfb"
    /// Bits 9-55 of L1 and standard L2 entries: offset in the file.
    static let offsetMask: UInt64 = 0x00FF_FFFF_FFFF_FE00
    static let compressedFlag: UInt64 = 1 << 62
    static let zeroFlag: UInt64 = 1

    /// True when the file starts with the qcow2 magic.
    public static func isQCOW2(_ url: URL) -> Bool {
        guard let file = try? ReadFile(url) else { return false }
        var bytes = [UInt8](repeating: 0, count: 4)
        guard (try? file.read(into: &bytes, count: 4, at: 0)) == 4 else { return false }
        return BigEndian.u32(bytes, 0) == magic
    }

    public static func header(of url: URL) throws(Failure) -> Header {
        let file = try ReadFile(url)
        return try readHeader(file)
    }

    /// Writes the active image of `source` to `destination` as a sparse raw
    /// file. `progress` gets (converted bytes, virtual size).
    public static func convert(
        _ source: URL,
        to destination: URL,
        progress: (UInt64, UInt64) -> Void = { _, _ in }
    ) throws(Failure) {
        let input = try ReadFile(source)
        let header = try readHeader(input)
        let clusterSize = header.clusterSize
        let entriesPerTable = clusterSize / 8
        let total = header.virtualSize

        let output = try WriteFile(destination, size: total)
        defer { output.close() }

        // L1 table: one entry per L2 table.
        var l1 = [UInt8](repeating: 0, count: header.l1Size * 8)
        try input.readExactly(into: &l1, count: l1.count, at: header.l1Offset, what: "L1 table")

        var table = [UInt8](repeating: 0, count: clusterSize)
        var cluster = [UInt8](repeating: 0, count: clusterSize)
        var compressed = [UInt8](repeating: 0, count: clusterSize * 2)
        let scratch = UnsafeMutableRawPointer.allocate(
            byteCount: max(1, compression_decode_scratch_buffer_size(COMPRESSION_ZLIB)),
            alignment: 16
        )
        defer { scratch.deallocate() }

        let bytesPerTable = UInt64(clusterSize) * UInt64(entriesPerTable)
        for l1Index in 0..<header.l1Size {
            let tableStart = UInt64(l1Index) * bytesPerTable
            if tableStart >= total { break }
            let l2Offset = BigEndian.u64(l1, l1Index * 8) & offsetMask
            if l2Offset == 0 {
                // Whole range unallocated: zeros, already a hole in the output.
                progress(min(tableStart + bytesPerTable, total), total)
                continue
            }
            try input.readExactly(into: &table, count: clusterSize, at: l2Offset, what: "L2 table")

            for l2Index in 0..<entriesPerTable {
                let guestOffset = tableStart + UInt64(l2Index) * UInt64(clusterSize)
                if guestOffset >= total { break }
                let length = Int(min(UInt64(clusterSize), total - guestOffset))
                let entry = BigEndian.u64(table, l2Index * 8)

                if entry & compressedFlag != 0 {
                    try inflate(
                        entry: entry,
                        header: header,
                        from: input,
                        into: &cluster,
                        length: length,
                        buffer: &compressed,
                        scratch: scratch
                    )
                } else {
                    if entry & zeroFlag != 0 { continue }
                    let hostOffset = entry & offsetMask
                    if hostOffset == 0 { continue }
                    try input.readExactly(into: &cluster, count: length, at: hostOffset, what: "data cluster")
                }

                if isZero(cluster, count: length) { continue }
                try output.write(cluster, count: length, at: guestOffset)
            }
            progress(min(tableStart + bytesPerTable, total), total)
        }
        try output.finish()
    }

    // MARK: Header

    static func readHeader(_ file: ReadFile) throws(Failure) -> Header {
        var bytes = [UInt8](repeating: 0, count: 112)
        let got = try file.read(into: &bytes, count: bytes.count, at: 0)
        guard got >= 72, BigEndian.u32(bytes, 0) == magic else { throw .notQCOW2 }

        let version = BigEndian.u32(bytes, 4)
        guard version == 2 || version == 3 else { throw .unsupported("version \(version)") }
        guard BigEndian.u64(bytes, 8) == 0 else {
            throw .unsupported("it has a backing file; convert the full chain with qemu-img first")
        }
        let clusterBits = Int(BigEndian.u32(bytes, 20))
        guard (9...21).contains(clusterBits) else { throw .corrupt("cluster_bits \(clusterBits)") }
        let virtualSize = BigEndian.u64(bytes, 24)
        guard BigEndian.u32(bytes, 32) == 0 else { throw .unsupported("encrypted") }
        let l1Size = Int(BigEndian.u32(bytes, 36))
        let l1Offset = BigEndian.u64(bytes, 40)

        if version == 3 {
            guard got >= 104 else { throw .corrupt("short version 3 header") }
            let incompatible = BigEndian.u64(bytes, 72)
            if incompatible & (1 << 1) != 0 { throw .corrupt("the image is marked corrupt") }
            if incompatible & (1 << 2) != 0 { throw .unsupported("external data file") }
            if incompatible & (1 << 4) != 0 { throw .unsupported("extended L2 entries") }
            // Bit 0 (dirty) only means refcounts may be stale; the data is readable.
            let known: UInt64 = 0b11111
            if incompatible & ~known != 0 {
                throw .unsupported("incompatible feature bits 0x\(String(incompatible, radix: 16))")
            }
            let headerLength = Int(BigEndian.u32(bytes, 100))
            if incompatible & (1 << 3) != 0 {
                guard headerLength > 104, got > 104 else { throw .corrupt("missing compression type") }
                let type = bytes[104]
                if type == 1 { throw .unsupported("zstd compression") }
                if type != 0 { throw .unsupported("compression type \(type)") }
            }
        }

        // Enough L1 entries to cover the virtual size, and nothing absurd.
        let clusterSize = UInt64(1) << UInt64(clusterBits)
        let bytesPerTable = clusterSize * (clusterSize / 8)
        let needed = (virtualSize + bytesPerTable - 1) / bytesPerTable
        guard UInt64(l1Size) >= needed else { throw .corrupt("L1 table too small for the virtual size") }
        guard l1Size <= 32 * 1024 * 1024 else { throw .corrupt("L1 table of \(l1Size) entries") }
        guard l1Offset & UInt64(clusterSize - 1) == 0 else { throw .corrupt("unaligned L1 table") }

        return Header(
            version: version,
            clusterBits: clusterBits,
            virtualSize: virtualSize,
            l1Size: l1Size,
            l1Offset: l1Offset
        )
    }

    // MARK: Compressed clusters

    /// Compressed L2 entry: bits 0..x-1 are the byte offset of the data, bits
    /// x..61 the number of extra 512-byte sectors it spans, x = 62 - (cluster_bits - 8).
    /// The data is raw DEFLATE (no zlib header), which is COMPRESSION_ZLIB.
    static func inflate(
        entry: UInt64,
        header: Header,
        from input: ReadFile,
        into cluster: inout [UInt8],
        length: Int,
        buffer: inout [UInt8],
        scratch: UnsafeMutableRawPointer
    ) throws(Failure) {
        let sectorBits = UInt64(header.clusterBits - 8)
        let x = 62 - sectorBits
        let hostOffset = entry & ((UInt64(1) << x) - 1)
        let extraSectors = (entry >> x) & ((UInt64(1) << sectorBits) - 1)
        let span = Int((extraSectors + 1) * 512 - (hostOffset & 511))
        guard hostOffset < input.size else { throw .corrupt("compressed cluster past the end of the file") }
        let available = Int(min(UInt64(span), input.size - hostOffset))
        if buffer.count < available {
            buffer = [UInt8](repeating: 0, count: available)
        }
        try input.readExactly(into: &buffer, count: available, at: hostOffset, what: "compressed cluster")

        let produced = cluster.withUnsafeMutableBufferPointer { out in
            buffer.withUnsafeBufferPointer { inp in
                compression_decode_buffer(
                    out.baseAddress!,
                    header.clusterSize,
                    inp.baseAddress!,
                    available,
                    scratch,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard produced >= length else {
            throw .corrupt("compressed cluster decoded to \(produced) bytes, expected \(length)")
        }
    }

    /// True when the first `count` bytes are all zero. The block equals itself
    /// shifted by one byte only when every byte equals the first; memcmp makes
    /// this fast even in debug builds.
    static func isZero(_ bytes: [UInt8], count: Int) -> Bool {
        guard count > 0 else { return true }
        return bytes.withUnsafeBytes { raw in
            let base = raw.baseAddress!
            return raw[0] == 0 && memcmp(base, base + 1, count - 1) == 0
        }
    }
}

// MARK: File access

enum BigEndian {
    static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        bytes[offset..<offset + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func u64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        bytes[offset..<offset + 8].reduce(0) { $0 << 8 | UInt64($1) }
    }
}

/// Read-only file with positioned reads. Closed on deinit.
final class ReadFile {
    let fd: Int32
    let size: UInt64

    init(_ url: URL) throws(QCOW2.Failure) {
        fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw .io("open \(url.path): \(String(cString: strerror(errno)))") }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            let reason = String(cString: strerror(errno))
            close(fd)
            throw .io("stat \(url.path): \(reason)")
        }
        size = UInt64(info.st_size)
    }

    deinit { close(fd) }

    /// Reads up to `count` bytes at `offset`. Fewer only at the end of the file.
    func read(into buffer: inout [UInt8], count: Int, at offset: UInt64) throws(QCOW2.Failure) -> Int {
        var done = 0
        while done < count {
            let n = buffer.withUnsafeMutableBytes { raw in
                pread(fd, raw.baseAddress! + done, count - done, off_t(offset) + off_t(done))
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw .io("read: \(String(cString: strerror(errno)))")
            }
            if n == 0 { break }
            done += n
        }
        return done
    }

    func readExactly(into buffer: inout [UInt8], count: Int, at offset: UInt64, what: String) throws(QCOW2.Failure) {
        guard try read(into: &buffer, count: count, at: offset) == count else {
            throw .corrupt("\(what) at offset \(offset) is past the end of the file")
        }
    }
}

/// Output file created at its final size, so unwritten ranges stay holes.
final class WriteFile {
    private var fd: Int32
    private let path: String

    init(_ url: URL, size: UInt64) throws(QCOW2.Failure) {
        path = url.path
        fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw .io("create \(path): \(String(cString: strerror(errno)))") }
        guard ftruncate(fd, off_t(size)) == 0 else {
            let reason = String(cString: strerror(errno))
            close()
            throw .io("resize \(path): \(reason)")
        }
    }

    func write(_ buffer: [UInt8], count: Int, at offset: UInt64) throws(QCOW2.Failure) {
        var done = 0
        while done < count {
            let n = buffer.withUnsafeBytes { raw in
                pwrite(fd, raw.baseAddress! + done, count - done, off_t(offset) + off_t(done))
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw .io("write \(path): \(String(cString: strerror(errno)))")
            }
            done += n
        }
    }

    /// Sets the file length; the bytes past the last write read as zeros.
    func resize(to size: UInt64) throws(QCOW2.Failure) {
        guard ftruncate(fd, off_t(size)) == 0 else {
            throw .io("resize \(path): \(String(cString: strerror(errno)))")
        }
    }

    /// Flushes to disk. Errors here (for example a full disk) are real errors.
    func finish() throws(QCOW2.Failure) {
        guard fsync(fd) == 0 else { throw .io("sync \(path): \(String(cString: strerror(errno)))") }
    }

    func close() {
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }

    deinit { close() }
}
