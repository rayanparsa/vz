// ImageFetcher.swift
//
// Download an artifact, check it against the distribution's checksum list,
// and unpack it into the images directory.
//
//   <cache>/<upstream file>   verified download, reused by the next fetch
//   <images>/<file name>      what a lab file points at
//
// The fetcher knows no distribution. A recipe describes what to fetch as an
// Artifact: where the file is (a FileSource), the checksum list, and how to
// unpack it (an Unpacker). The network sits behind Downloading so tests can
// replace it.

import CryptoKit
import Foundation

public enum Digest: String, Sendable {
    case sha256, sha512
}

/// Where the upstream file is, given the checksum list.
public protocol FileSource: Sendable {
    /// The upstream file name (as listed in the checksum list) and its URL.
    func resolve(checksumList: String) throws -> (name: String, url: URL)
}

/// A file with a fixed URL.
public struct FixedFile: FileSource {
    public let url: URL

    public init(_ url: URL) {
        self.url = url
    }

    public func resolve(checksumList: String) throws -> (name: String, url: URL) {
        (url.lastPathComponent, url)
    }
}

/// A file whose name changes with each point release (debian-13.8.0-...): the
/// newest name in the checksum list that starts with `prefix` and ends with
/// `suffix`, in `folder`.
public struct NewestListedFile: FileSource {
    public let folder: URL
    public let prefix: String
    public let suffix: String

    public init(in folder: URL, prefix: String, suffix: String) {
        self.folder = folder
        self.prefix = prefix
        self.suffix = suffix
    }

    public func resolve(checksumList: String) throws -> (name: String, url: URL) {
        let names = ChecksumList.names(in: checksumList).filter {
            $0.hasPrefix(prefix) && $0.hasSuffix(suffix) && !$0.contains("/")
        }
        guard let name = names.max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) else {
            throw ImageFetcher.Failure.notListed("\(prefix)*\(suffix)")
        }
        return (name, folder.appendingPathComponent(name))
    }
}

/// Everything the fetcher needs to know about one image.
public struct Artifact: Sendable {
    public let source: any FileSource
    /// The checksum list published next to the file. Not fetched when `pinnedChecksums` is set.
    public let checksums: URL
    /// Checksum list text, when the publisher does not serve one. The download is still verified against it.
    public let pinnedChecksums: String?
    public let digest: Digest
    public let unpacker: any Unpacker
    /// Name of the result in the images directory.
    public let fileName: String

    public init(
        source: any FileSource,
        checksums: URL,
        digest: Digest,
        unpacker: any Unpacker,
        fileName: String,
        pinnedChecksums: String? = nil
    ) {
        self.source = source
        self.checksums = checksums
        self.pinnedChecksums = pinnedChecksums
        self.digest = digest
        self.unpacker = unpacker
        self.fileName = fileName
    }
}

/// The network, as the fetcher uses it.
public protocol Downloading: Sendable {
    func text(_ url: URL) async throws -> String
    func file(_ url: URL, to destination: URL, progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws
    /// The size of `url` in bytes, when the server says.
    func size(_ url: URL) async throws -> Int64?
}

extension Downloading {
    public func size(_ url: URL) async throws -> Int64? { nil }
}

public struct ImageFetcher: Sendable {
    public enum Event: Sendable, Equatable {
        /// A step that is not a download, described for the user.
        case preparing(String)
        case fetchingChecksums(String)
        /// The exact URL of the file, once known: shown so users see who publishes it.
        case source(URL)
        case reusingDownload
        case downloading(file: String, received: Int64, total: Int64?)
        case verifying(Digest)
        case unpacking(verb: String, done: UInt64, total: UInt64?)
    }

    public enum Failure: Error, CustomStringConvertible, LocalizedError, Equatable {
        case http(URL, Int)
        case network(URL, String)
        case notListed(String)
        case checksumMismatch(String)

        public var description: String {
            switch self {
            case .http(let url, let status):
                "download failed: HTTP \(status) for \(url.absoluteString)"
            case .network(let url, let reason):
                "download failed: \(reason) (\(url.absoluteString))"
            case .notListed(let file):
                "\(file) is not in the checksum list; the release may have moved"
            case .checksumMismatch(let file):
                "\(file) does not match its published checksum. The mirror may be updating; try again later."
            }
        }

        public var errorDescription: String? { description }
    }

    public let imagesDirectory: URL
    public let cacheDirectory: URL
    public let network: any Downloading

    public init(imagesDirectory: URL, cacheDirectory: URL, network: any Downloading = URLSessionDownloading()) {
        self.imagesDirectory = imagesDirectory
        self.cacheDirectory = cacheDirectory
        self.network = network
    }

    /// Where `artifact` ends up.
    public func destination(of artifact: Artifact) -> URL {
        imagesDirectory.appendingPathComponent(artifact.fileName)
    }

    /// Downloads (or reuses a verified download), then writes the destination,
    /// replacing any file already there.
    public func fetch(_ artifact: Artifact, events: @escaping @Sendable (Event) -> Void = { _ in }) async throws -> URL
    {
        let fm = FileManager.default
        try fm.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        let list: String
        if let pinned = artifact.pinnedChecksums {
            events(.fetchingChecksums("pinned \(artifact.digest.rawValue)"))
            list = pinned
        } else {
            events(.fetchingChecksums(artifact.checksums.lastPathComponent))
            list = try await network.text(artifact.checksums)
        }
        let (file, url) = try artifact.source.resolve(checksumList: list)
        events(.source(url))
        guard let expected = ChecksumList.digest(for: file, in: list) else {
            throw Failure.notListed(file)
        }

        let download = cacheDirectory.appendingPathComponent(file)
        if fm.fileExists(atPath: download.path), (try? Self.hexDigest(of: download, artifact.digest)) == expected {
            events(.reusingDownload)
        } else {
            let partial = download.appendingPathExtension("partial")
            try? fm.removeItem(at: partial)
            try await network.file(url, to: partial) { received, total in
                events(.downloading(file: file, received: received, total: total))
            }
            events(.verifying(artifact.digest))
            guard try Self.hexDigest(of: partial, artifact.digest) == expected else {
                try? fm.removeItem(at: partial)
                throw Failure.checksumMismatch(file)
            }
            try? fm.removeItem(at: download)
            try fm.moveItem(at: partial, to: download)
        }

        // Written next to the final path and renamed into place, so an
        // interrupted fetch never leaves a half-written file under the final name.
        let staging = imagesDirectory.appendingPathComponent(".\(artifact.fileName).partial", isDirectory: true)
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let unpacked = staging.appendingPathComponent(artifact.fileName)
        let verb = artifact.unpacker.verb
        try artifact.unpacker.unpack(download, to: unpacked) { done, total in
            events(.unpacking(verb: verb, done: done, total: total))
        }

        let final = destination(of: artifact)
        if fm.fileExists(atPath: final.path) {
            _ = try fm.replaceItemAt(final, withItemAt: unpacked)
        } else {
            try fm.moveItem(at: unpacked, to: final)
        }
        return final
    }

    /// Hex digest of a file, read in 8 MiB chunks.
    public static func hexDigest(of url: URL, _ digest: Digest) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var sha256 = SHA256()
        var sha512 = SHA512()
        while let chunk = try handle.read(upToCount: 8 << 20), !chunk.isEmpty {
            switch digest {
            case .sha256: sha256.update(data: chunk)
            case .sha512: sha512.update(data: chunk)
            }
        }
        let bytes: [UInt8] =
            switch digest {
            case .sha256: Array(sha256.finalize())
            case .sha512: Array(sha512.finalize())
            }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
