// Talos.swift
//
// Talos Linux nocloud disk, arm64. The image factory builds it from one
// schematic (console on tty1 and hvc0, so the screen and the virtio serial
// port both get the console) and does not publish a checksum list, so the
// sha256 of that exact file is pinned here. The nocloud image reads the
// cidata seed: user-data is a Talos machine config.

import Foundation
import LabCore
import LabImages

public struct TalosDisk: DownloadImageMaker {
    /// Talos release. The schematic and digest below belong to this version.
    public static let version = "1.14.7"
    /// Image factory schematic: extra kernel args `console=tty1` and `console=hvc0`.
    public static let schematic = "447afdd974e25b7b18dcf4d83093c5dc3ce4791b0a86a1baf5e79f9b1ceab723"
    /// sha256 of nocloud-arm64.raw.xz for `schematic` at `version`.
    public static let sha256 = "6efd2d427bab7959e7997450843d0a63768d24737f77336fe807e51cae474fe1"

    public let aliases: [String]
    public let reference = ImageReference(.disk, "talos-\(TalosDisk.version)")

    public init(aliases: [String] = []) {
        self.aliases = aliases
    }

    public var title: String { "Talos Linux \(Self.version)" }
    public var notes: String { "nocloud; init is a machine config" }

    public var artifact: Artifact {
        let base = "https://factory.talos.dev/image/\(Self.schematic)/v\(Self.version)/"
        let file = "nocloud-arm64.raw.xz"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file)!,
            digest: .sha256,
            unpacker: XZToRaw(),
            fileName: "talos-\(Self.version)-nocloud-arm64.raw",
            pinnedChecksums: "\(Self.sha256)  \(file)\n"
        )
    }

    public func labFileLines(path: String) -> [String] {
        [
            "disks: [{ path: \(path), overlay: true }]",
            "init: a folder whose user-data is a Talos machine config (version: v1alpha1)",
            "A #cloud-config seed leaves the node in maintenance mode. Reach the node with talosctl",
        ]
    }
}
