// FetcherTests.swift
//
// Checksum lists, file sources, and a whole fetch over a fake network: the
// fetcher only talks to the network through Downloading, so no test here
// touches the internet.

import Foundation
import Synchronization
import Testing

@testable import LabImages

@Suite struct ChecksumListTests {
    @Test func checksumListFormats() {
        let text = """
            50e24e1fb79e89116e939d90aa7738f7af48c442fa1bc2510131e0b39c50348e *noble-server-cloudimg-arm64.img
            04b5d50a965ab917  debian-13-genericcloud-arm64.tar.xz
            ABCDEF  upper.img
            nothex  bad.img
            """
        #expect(
            ChecksumList.digest(for: "noble-server-cloudimg-arm64.img", in: text)
                == "50e24e1fb79e89116e939d90aa7738f7af48c442fa1bc2510131e0b39c50348e"
        )
        #expect(ChecksumList.digest(for: "debian-13-genericcloud-arm64.tar.xz", in: text) == "04b5d50a965ab917")
        #expect(ChecksumList.digest(for: "upper.img", in: text) == "abcdef")
        #expect(ChecksumList.digest(for: "bad.img", in: text) == nil)
        #expect(ChecksumList.digest(for: "missing.img", in: text) == nil)
    }

    @Test func bsdAndSingleDigestFormats() {
        let fedora = """
            -----BEGIN PGP SIGNED MESSAGE-----
            Hash: SHA256

            # Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2: 528154624 bytes
            SHA256 (Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2) = 55C60A3B80d3616a
            SHA256 (Other (copy).qcow2) = abcd
            """
        #expect(
            ChecksumList.digest(for: "Fedora-Cloud-Base-Generic-44-1.7.aarch64.qcow2", in: fedora) == "55c60a3b80d3616a"
        )
        #expect(ChecksumList.digest(for: "Other (copy).qcow2", in: fedora) == "abcd")
        #expect(ChecksumList.digest(for: "missing.qcow2", in: fedora) == nil)
        #expect(ChecksumList.digest(for: "alpine.qcow2", in: "c80b2693236ac0c1\n") == "c80b2693236ac0c1")
    }

    @Test func listedNames() {
        let list = """
            1111  debian-13.8.0-arm64-netinst.iso
            2222  debian-13.10.0-arm64-netinst.iso
            3333  debian-13.9.0-arm64-DVD-1.iso
            SHA256 (debian-edu-13.9.0-arm64-netinst.iso) = 4444
            """
        #expect(
            ChecksumList.names(in: list) == [
                "debian-13.8.0-arm64-netinst.iso", "debian-13.10.0-arm64-netinst.iso",
                "debian-13.9.0-arm64-DVD-1.iso", "debian-edu-13.9.0-arm64-netinst.iso",
            ]
        )
    }
}

@Suite struct FileSourceTests {
    @Test func newestListedFileFollowsPointReleases() throws {
        let list = """
            1111  debian-13.8.0-arm64-netinst.iso
            2222  debian-13.10.0-arm64-netinst.iso
            3333  debian-13.9.0-arm64-DVD-1.iso
            """
        let folder = URL(string: "https://example.org/iso/")!
        let source = NewestListedFile(in: folder, prefix: "debian-13.", suffix: "-arm64-netinst.iso")
        let (name, url) = try source.resolve(checksumList: list)
        // 13.10 is newer than 13.8: numeric, not string, order.
        #expect(name == "debian-13.10.0-arm64-netinst.iso")
        #expect(url.absoluteString == "https://example.org/iso/debian-13.10.0-arm64-netinst.iso")
        #expect(throws: ImageFetcher.Failure.self) { try source.resolve(checksumList: "1111  other.iso\n") }
    }

    @Test func fixedFileIgnoresTheList() throws {
        let source = FixedFile(URL(string: "https://example.org/a/noble.img")!)
        #expect(try source.resolve(checksumList: "").name == "noble.img")
    }
}

/// A network that serves fixed bytes and counts downloads.
final class FakeNetwork: Downloading {
    let files: [URL: Data]
    let downloads = Mutex(0)

    init(_ files: [URL: Data]) {
        self.files = files
    }

    func text(_ url: URL) async throws -> String {
        guard let data = files[url] else { throw ImageFetcher.Failure.http(url, 404) }
        return String(decoding: data, as: UTF8.self)
    }

    func file(_ url: URL, to destination: URL, progress: @escaping @Sendable (Int64, Int64?) -> Void) async throws {
        guard let data = files[url] else { throw ImageFetcher.Failure.http(url, 404) }
        downloads.withLock { $0 += 1 }
        try data.write(to: destination)
        progress(Int64(data.count), Int64(data.count))
    }
}

@Suite struct ImageFetcherTests {
    static let folder = URL(string: "https://example.org/images/")!
    static let payload = Data("pretend this is an ISO".utf8)

    static func artifact() -> Artifact {
        Artifact(
            source: FixedFile(folder.appendingPathComponent("os-1.0.iso")),
            checksums: folder.appendingPathComponent("SHA256SUMS"),
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "os.iso"
        )
    }

    static func temporary() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("lab-fetch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func digest(_ data: Data) throws -> String {
        let file = try temporary().appendingPathComponent("x")
        try data.write(to: file)
        return try ImageFetcher.hexDigest(of: file, .sha256)
    }

    @Test func fetchesVerifiesAndReusesTheDownload() async throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let list = "\(try Self.digest(Self.payload))  os-1.0.iso\n"
        let network = FakeNetwork([
            Self.folder.appendingPathComponent("SHA256SUMS"): Data(list.utf8),
            Self.folder.appendingPathComponent("os-1.0.iso"): Self.payload,
        ])
        let fetcher = ImageFetcher(
            imagesDirectory: root.appendingPathComponent("images"),
            cacheDirectory: root.appendingPathComponent("cache"),
            network: network
        )

        let path = try await fetcher.fetch(Self.artifact())
        #expect(path.lastPathComponent == "os.iso")
        #expect(try Data(contentsOf: path) == Self.payload)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("cache/os-1.0.iso").path))

        // A second fetch checks the cached download and does not download again.
        let events = Mutex<[ImageFetcher.Event]>([])
        _ = try await fetcher.fetch(Self.artifact()) { event in events.withLock { $0.append(event) } }
        #expect(network.downloads.withLock { $0 } == 1)
        #expect(events.withLock { $0 }.contains(.reusingDownload))
    }

    @Test func rejectsAChecksumMismatch() async throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let network = FakeNetwork([
            Self.folder.appendingPathComponent("SHA256SUMS"): Data("abcd  os-1.0.iso\n".utf8),
            Self.folder.appendingPathComponent("os-1.0.iso"): Self.payload,
        ])
        let fetcher = ImageFetcher(
            imagesDirectory: root.appendingPathComponent("images"),
            cacheDirectory: root.appendingPathComponent("cache"),
            network: network
        )
        await #expect(throws: ImageFetcher.Failure.checksumMismatch("os-1.0.iso")) {
            _ = try await fetcher.fetch(Self.artifact())
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("images/os.iso").path))
    }

    @Test func usesAPinnedChecksumList() async throws {
        let root = try Self.temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        let digest = try Self.digest(Self.payload)
        // The checksum URL is absent from the fake network: a fetch of it would fail.
        let artifact = Artifact(
            source: FixedFile(Self.folder.appendingPathComponent("os-1.0.iso")),
            checksums: Self.folder.appendingPathComponent("SHA256SUMS"),
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "os.iso",
            pinnedChecksums: "\(digest)  os-1.0.iso\n"
        )
        let network = FakeNetwork([
            Self.folder.appendingPathComponent("os-1.0.iso"): Self.payload
        ])
        let fetcher = ImageFetcher(
            imagesDirectory: root.appendingPathComponent("images"),
            cacheDirectory: root.appendingPathComponent("cache"),
            network: network
        )
        let path = try await fetcher.fetch(artifact)
        #expect(try Data(contentsOf: path) == Self.payload)
    }
}
