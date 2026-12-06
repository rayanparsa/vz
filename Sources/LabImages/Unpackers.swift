// Unpackers.swift
//
// Turn a verified download into the file a lab uses. One type per format;
// a recipe picks the one its distribution needs, so the fetcher never asks
// which format it has.
//
//   TarXZMember   one raw disk inside a tar.xz archive (Debian)
//   QCOW2ToRaw    a qcow2 disk, converted to sparse raw (Ubuntu, Fedora, ...)
//   XZToRaw       a raw disk compressed with xz
//   GzipToRaw     a raw disk compressed with gzip (OpenWrt)
//   KeepAsIs      used as downloaded (installer ISOs)

import Compression
import Foundation
import Synchronization

/// Progress of an unpack: bytes written, and the total when it is known.
public typealias UnpackProgress = (_ done: UInt64, _ total: UInt64?) -> Void

public protocol Unpacker: Sendable {
    /// Shown while it runs, for example "Unpacking".
    var verb: String { get }
    func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws
}

public struct UnpackFailure: Error, CustomStringConvertible, LocalizedError, Equatable {
    public let reason: String
    public init(_ reason: String) { self.reason = reason }
    public var description: String { reason }
    public var errorDescription: String? { reason }
}

// MARK: - tar.xz

/// Streams one member out of a tar.xz archive with bsdtar and writes it sparse.
public struct TarXZMember: Unpacker {
    public let member: String
    public var verb: String { "Unpacking" }

    public init(member: String) {
        self.member = member
    }

    public func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws {
        let tool = try PipedTool("/usr/bin/tar", ["-x", "-J", "-O", "-f", download.path, member])
        let file = try WriteFile(destination, size: 0)
        defer { file.close() }
        let writer = SparseWriter(file) { progress($0, nil) }
        while let chunk = try tool.output.read(upToCount: SparseWriter.blockSize), !chunk.isEmpty {
            try chunk.withUnsafeBytes { try writer.append($0) }
        }
        try tool.finish(name: "tar")
        guard try writer.finish() > 0 else { throw UnpackFailure("\(download.lastPathComponent) has no \(member)") }
    }
}

// MARK: - qcow2

/// qcow2 -> sparse raw. Uses qemu-img when it is installed, otherwise the
/// built-in converter in QCOW2.swift.
public struct QCOW2ToRaw: Unpacker {
    public var verb: String { "Converting to raw" }

    public init() {}

    public func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws {
        if let qemuImg = Self.qemuImgPath() {
            try Self.convertWithQemuImg(qemuImg, download, to: destination, progress: progress)
        } else {
            try QCOW2.convert(download, to: destination) { done, total in progress(done, total) }
        }
    }

    /// qemu-img from PATH, or from the Homebrew prefixes when vz runs
    /// with a minimal PATH.
    public static func qemuImgPath() -> String? {
        let fm = FileManager.default
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let directories = path.split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin"]
        for directory in directories where !directory.isEmpty {
            let candidate = (directory as NSString).appendingPathComponent("qemu-img")
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    /// `qemu-img convert` skips zero runs, so the raw file stays sparse.
    /// `-p` prints "(42.00/100%)" to stdout.
    static func convertWithQemuImg(
        _ qemuImg: String,
        _ source: URL,
        to destination: URL,
        progress: UnpackProgress
    ) throws {
        let total = try? QCOW2.header(of: source).virtualSize
        let tool = try PipedTool(qemuImg, ["convert", "-p", "-f", "qcow2", "-O", "raw", source.path, destination.path])
        var pending = ""
        while let chunk = try tool.output.read(upToCount: 4096), !chunk.isEmpty {
            pending += String(decoding: chunk, as: UTF8.self)
            // Keep only the text after the last complete "(x/100%)".
            while let open = pending.firstIndex(of: "("), let close = pending[open...].firstIndex(of: ")") {
                let inside = pending[pending.index(after: open)..<close]
                if let slash = inside.firstIndex(of: "/"), let percent = Double(inside[..<slash]), let total {
                    progress(UInt64(percent / 100 * Double(total)), total)
                }
                pending = String(pending[pending.index(after: close)...])
            }
        }
        try tool.finish(name: "qemu-img")
        if let total { progress(total, total) }
    }
}

// MARK: - xz

/// A raw disk compressed with xz. The Compression framework's LZMA decoder
/// reads the .xz format; bsdtar does not open a bare .xz.
public struct XZToRaw: Unpacker {
    public var verb: String { "Unpacking" }

    public init() {}

    public func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws {
        let input = try FileHandle(forReadingFrom: download)
        defer { try? input.close() }
        let file = try WriteFile(destination, size: 0)
        defer { file.close() }
        let writer = SparseWriter(file) { progress($0, nil) }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA) == COMPRESSION_STATUS_OK
        else {
            throw UnpackFailure("cannot start the xz decoder")
        }
        defer { compression_stream_destroy(stream) }

        let capacity = 1 << 20
        let source = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { source.deallocate() }
        let target = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { target.deallocate() }
        stream.pointee.src_ptr = UnsafePointer(source)
        stream.pointee.src_size = 0
        var endOfInput = false

        while true {
            if stream.pointee.src_size == 0 && !endOfInput {
                let chunk = try input.read(upToCount: capacity) ?? Data()
                if chunk.isEmpty {
                    endOfInput = true
                } else {
                    chunk.copyBytes(to: source, count: chunk.count)
                }
                stream.pointee.src_ptr = UnsafePointer(source)
                stream.pointee.src_size = chunk.count
            }
            stream.pointee.dst_ptr = target
            stream.pointee.dst_size = capacity
            let flags = endOfInput ? Int32(bitPattern: COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            let status = compression_stream_process(stream, flags)
            let produced = capacity - stream.pointee.dst_size
            if produced > 0 {
                try writer.append(UnsafeRawBufferPointer(start: target, count: produced))
            }
            if status == COMPRESSION_STATUS_END { break }
            guard status == COMPRESSION_STATUS_OK else {
                throw UnpackFailure("\(download.lastPathComponent) is not a valid xz file")
            }
            if endOfInput && produced == 0 && stream.pointee.src_size == 0 {
                throw UnpackFailure("\(download.lastPathComponent) ends early")
            }
        }
        guard try writer.finish() > 0 else { throw UnpackFailure("\(download.lastPathComponent) is empty") }
    }
}

// MARK: - gzip

/// A raw disk compressed with gzip, streamed through /usr/bin/gzip.
public struct GzipToRaw: Unpacker {
    public var verb: String { "Unpacking" }

    public init() {}

    public func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws {
        let tool = try PipedTool("/usr/bin/gzip", ["-d", "-c", download.path])
        let file = try WriteFile(destination, size: 0)
        defer { file.close() }
        let writer = SparseWriter(file) { progress($0, nil) }
        while let chunk = try tool.output.read(upToCount: SparseWriter.blockSize), !chunk.isEmpty {
            try chunk.withUnsafeBytes { try writer.append($0) }
        }
        // OpenWrt appends a signature after the gzip stream: gzip warns ("trailing garbage
        // ignored") and exits 2, but the disk is complete.
        try tool.finish(name: "gzip", accepting: [0, 2])
        guard try writer.finish() > 0 else { throw UnpackFailure("\(download.lastPathComponent) is empty") }
    }
}

// MARK: - as is

/// Used as downloaded. On APFS the copy is a clone: no second copy of the bytes.
public struct KeepAsIs: Unpacker {
    public var verb: String { "Copying" }

    public init() {}

    public func unpack(_ download: URL, to destination: URL, progress: @escaping UnpackProgress) throws {
        try FileManager.default.copyItem(at: download, to: destination)
    }
}

// MARK: - Helpers

/// A child process whose stdout is read by the caller. Stderr is drained on
/// its own thread so a chatty tool cannot block on a full pipe. The drain
/// writes `messages` under the lock and signals; finish() reads after the signal.
final class PipedTool: @unchecked Sendable {
    let output: FileHandle
    private let process = Process()
    private let messages = Mutex(Data())
    private let drained = DispatchSemaphore(value: 0)

    init(_ executable: String, _ arguments: [String]) throws {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        output = stdout.fileHandleForReading
        try process.run()
        DispatchQueue.global().async { [self] in
            let data = stderr.fileHandleForReading.readDataToEndOfFile()
            messages.withLock { $0 = data }
            drained.signal()
        }
    }

    /// Waits for the tool and throws its stderr when it failed.
    func finish(name: String, accepting statuses: Set<Int32> = [0]) throws {
        process.waitUntilExit()
        drained.wait()
        guard statuses.contains(process.terminationStatus) else {
            let text = String(decoding: messages.withLock { $0 }, as: UTF8.self)
            throw UnpackFailure(
                "\(name) failed (\(process.terminationStatus)): \(text.trimmingCharacters(in: .whitespacesAndNewlines))"
            )
        }
    }
}

/// Writes a stream to a file in 64 KiB blocks. Blocks of zeros are skipped,
/// so they stay holes and the file stays sparse. (bsdtar -S does not make
/// holes on APFS, so a 3 GiB Debian disk would otherwise take 2.8 GiB.)
final class SparseWriter {
    static let blockSize = 64 * 1024

    private let file: WriteFile
    private let progress: (UInt64) -> Void
    private var block = [UInt8](repeating: 0, count: SparseWriter.blockSize)
    private var filled = 0
    private var offset: UInt64 = 0
    /// The length is unknown until the stream ends. Keep the file sized ahead
    /// of the writes: on APFS, writing past the end of a file can allocate the
    /// gap, while a gap below the current length stays a hole.
    private var reserved: UInt64 = 0

    init(_ file: WriteFile, progress: @escaping (UInt64) -> Void) {
        self.file = file
        self.progress = progress
    }

    func append(_ bytes: UnsafeRawBufferPointer) throws {
        var index = 0
        while index < bytes.count {
            let take = min(Self.blockSize - filled, bytes.count - index)
            block.withUnsafeMutableBytes { raw in
                raw.baseAddress!.advanced(by: filled).copyMemory(
                    from: bytes.baseAddress!.advanced(by: index),
                    byteCount: take
                )
            }
            filled += take
            index += take
            if filled == Self.blockSize { try flush() }
        }
    }

    /// Writes what is left, sets the final length, and returns it.
    func finish() throws -> UInt64 {
        try flush()
        if offset > 0 {
            try file.resize(to: offset)
            try file.finish()
        }
        return offset
    }

    private func flush() throws {
        if filled > 0, !QCOW2.isZero(block, count: filled) {
            let end = offset + UInt64(filled)
            if end > reserved {
                reserved = end + (1 << 30)
                try file.resize(to: reserved)
            }
            try file.write(block, count: filled, at: offset)
        }
        offset += UInt64(filled)
        filled = 0
        progress(offset)
    }
}
