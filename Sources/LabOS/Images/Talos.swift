// Talos.swift
//
// Talos Linux metal disk, arm64, from the image factory. The schematic sets
// console=tty0 and console=hvc0, so the display and `vz node console` both show
// the console (with hvc0 alone the guest resets before it prints anything). A node
// boots it without init into maintenance mode and is configured with talosctl.
// The factory publishes no checksum list, so the sha256 of this file is pinned.

import Foundation
import LabCore
import LabImages

public struct TalosDisk: DownloadImageMaker {
    /// Talos release. The schematic and digest below belong to this version.
    public static let version = "1.14.7"
    /// Image factory schematic: `customization: { extraKernelArgs: [console=tty0, console=hvc0] }`.
    public static let schematic = "8806b1b2e9324cd325c5372e3e9c57dc1a9bc2cc44f4950fa013ce4b0db29182"
    /// sha256 of metal-arm64.raw.xz for `schematic` at `version`.
    public static let sha256 = "2ce9460d242e6259cdcc0003029a9500a04faeb19a666f4e0238217244e63f0b"

    public let aliases: [String]
    public let reference = ImageReference(.disk, "talos-\(TalosDisk.version)")

    public init(aliases: [String] = []) {
        self.aliases = aliases
    }

    public var title: String { "Talos Linux \(Self.version)" }
    public var notes: String { "no init; set up with talosctl" }

    public var artifact: Artifact {
        let base = "https://factory.talos.dev/image/\(Self.schematic)/v\(Self.version)/"
        let file = "metal-arm64.raw.xz"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file)!,
            digest: .sha256,
            unpacker: XZToRaw(),
            fileName: "talos-\(Self.version)-metal-arm64.raw",
            pinnedChecksums: "\(Self.sha256)  \(file)\n"
        )
    }

    public func labFileLines(path: String) -> [String] {
        LabFileLines.cloudDisk(path: path) + [
            "No init: the node boots into maintenance mode. Configure it with talosctl apply-config --insecure"
        ]
    }
}
