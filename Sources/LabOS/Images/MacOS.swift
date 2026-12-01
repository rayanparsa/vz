// MacOS.swift
//
// The macOS restore image (IPSW). Apple publishes no checksum list;
// Virtualization finds the newest restore image this Mac can run, and checks
// the downloaded file itself. A node lists the IPSW under `disks` with
// `platform: apple`; ApplePlatform installs macOS from it on the first start.

import Foundation
import LabCore
import LabImages
import LabRuntime

public struct MacOSImage: ImageMaker {
    public let reference = ImageReference(.ipsw, "macos")
    public let aliases: [String]

    public init(aliases: [String] = []) {
        self.aliases = aliases
    }

    public var title: String { "macOS, the newest this Mac supports" }
    public var notes: String { "installs on the first start" }
    public var fileName: String { "macos-arm64.ipsw" }
    /// Until a full install has passed on this version of vz.
    public var support: Support {
        .experimental("the macOS install has not been tested end to end yet")
    }

    /// Free space kept on top of the download.
    static let margin: Int64 = 2 << 30
    /// Assumed when the server does not say: macOS 27 restore images are about 26 GB.
    static let typicalSize: Int64 = 26_000_000_000

    public func fetch(
        with fetcher: ImageFetcher,
        events: @escaping @Sendable (ImageFetcher.Event) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let folder = fetcher.imagesDirectory
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        events(.preparing("Asking Apple for the newest macOS this Mac can run"))
        let latest = try await MacRestoreImages.latestSupported()
        events(.source(latest.url))
        let size = try await fetcher.network.size(latest.url) ?? Self.typicalSize
        let free =
            try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        guard free >= size + Self.margin else {
            throw RuntimeError.host(
                "macOS \(latest.version) is a \(Self.gigabytes(size)) download, and \(folder.path) has \(Self.gigabytes(free)) free. "
                    + "Installing it later needs about 20 GB more for the VM's disk."
            )
        }
        events(.preparing("Downloading macOS \(latest.version) (\(latest.build)), \(Self.gigabytes(size))"))
        // The partial file keeps the .ipsw extension: Virtualization reads it by extension.
        let partial = folder.appendingPathComponent(".partial-\(fileName)")
        try? fm.removeItem(at: partial)
        try await fetcher.network.file(latest.url, to: partial) { received, total in
            events(.downloading(file: "macOS \(latest.version) (\(latest.build))", received: received, total: total))
        }
        events(.preparing("Checking the restore image"))
        do {
            _ = try await MacRestoreImages.inspect(partial)
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
        let destination = folder.appendingPathComponent(fileName)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: partial)
        } else {
            try fm.moveItem(at: partial, to: destination)
        }
        return destination
    }

    static func gigabytes(_ bytes: Int64) -> String {
        String(format: "%.1f GB", Double(bytes) / 1e9)
    }

    public func labFileLines(path: String) -> [String] {
        [
            "platform: apple",
            "cpus: 4",
            "memory: 8GiB",
            "disks: [{ path: \(path) }, { path: macos.asif, size: 80GiB }]",
            "init: user-data, a #cloud-config with users: [{ name: lab, plain_text_passwd: lab }] (Remote Login is on)",
            "The first \(Product.name) up installs macOS (20 to 30 minutes): watch \(Product.name) node ls, then \(Product.name) node display <node>",
        ]
    }
}
