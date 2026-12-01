// ImageMaker.swift
//
// One image maker per catalog image. Each OS publishes its images its own
// way (a raw disk in tar.xz, a qcow2, an ISO, a macOS restore image), so each
// image gets a maker that knows how to fetch it and turn it into the file a
// node lists under `disks`. That is all a maker does: it never builds a VM.
// Machines come from platforms (see Platforms/), whatever the disk holds.
//
// Makers never import or call each other. When two images share behavior
// (two Debian releases), they share a helper in their own family's file,
// never a base class.

import Foundation
import LabCore
import LabImages

/// How well vz knows an image works.
public enum Support: Sendable, Equatable {
    /// Boot-tested: reaches a login prompt or its own ready signal.
    case tested
    /// Listed so it can be pulled and tried; the reason says what is missing.
    case experimental(String)

    public var label: String {
        switch self {
        case .tested: "tested"
        case .experimental: "experimental"
        }
    }
}

/// A catalog image: something `vz image pull` can fetch and prepare.
public protocol ImageMaker: Sendable {
    var reference: ImageReference { get }
    /// Distribution and release, for listings.
    var title: String { get }
    /// Short remark for listings.
    var notes: String { get }
    /// Other names on the command line, for example "debian".
    var aliases: [String] { get }
    var support: Support { get }
    /// Name of the prepared file in the images directory.
    var fileName: String { get }
    /// Where the image is published, known before a pull: the folder of its checksum list.
    /// Nil when only the pull finds out (the macOS restore image).
    var source: URL? { get }

    /// The node lines to paste for the prepared file.
    func labFileLines(path: String) -> [String]

    /// Download and prepare the image into the fetcher's images directory.
    func fetch(with fetcher: ImageFetcher, events: @escaping @Sendable (ImageFetcher.Event) -> Void) async throws -> URL
}

extension ImageMaker {
    public var source: URL? { nil }
    public var aliases: [String] { [] }
    public var support: Support { .tested }

    /// True when `name` is this image's name or one of its aliases.
    public func answers(to name: String) -> Bool {
        let wanted = name.lowercased()
        return reference.name == wanted || aliases.contains(wanted)
    }
}

/// An image published as a file with a checksum list: ImageFetcher downloads,
/// verifies and unpacks it as `artifact` says. The Linux images are these.
public protocol DownloadImageMaker: ImageMaker {
    var artifact: Artifact { get }
}

extension DownloadImageMaker {
    public var fileName: String { artifact.fileName }
    public var source: URL? { artifact.checksums.deletingLastPathComponent() }

    public func fetch(
        with fetcher: ImageFetcher,
        events: @escaping @Sendable (ImageFetcher.Event) -> Void
    ) async throws -> URL {
        try await fetcher.fetch(artifact, events: events)
    }
}

/// The lab-file lines makers print after a pull. A node names the file.
public enum LabFileLines {
    /// A cloud disk, booted from a copy-on-write overlay.
    public static func cloudDisk(path: String) -> [String] {
        ["disks: [{ path: \(path), overlay: true }]"]
    }

    /// An installer ISO on the USB bus, next to an empty disk to install to.
    public static func installer(path: String) -> [String] {
        [
            "disks: [{ bus: usb, path: \(path), readOnly: true }, { bus: virtio, path: disks/root.asif, size: 20GiB }]",
            "Then \(Product.name) up and \(Product.name) node display <node> to run the installer",
        ]
    }
}
