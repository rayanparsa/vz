// OpenWrt.swift
//
// OpenWrt for the armsr target (Arm SystemReady: UEFI, virtio), the ext4
// combined EFI image, gzip compressed. OpenWrt has no cloud-init: configure it
// on the console with uci, like a real router.

import Foundation
import LabCore
import LabImages

public struct OpenWrtDisk: DownloadImageMaker {
    public let release: String
    public let reference: ImageReference
    public let aliases: [String]

    /// `release` is the full release, for example "25.12.6".
    public init(release: String, aliases: [String] = []) {
        self.release = release
        let series = release.split(separator: ".").prefix(2).joined(separator: ".")
        self.reference = ImageReference(.disk, "openwrt-\(series)")
        self.aliases = aliases
    }

    public var title: String { "OpenWrt \(release) armsr" }
    public var notes: String { "router OS; no cloud-init, uci on the console" }

    public var artifact: Artifact {
        let base = "https://downloads.openwrt.org/releases/\(release)/targets/armsr/armv8/"
        return Artifact(
            source: FixedFile(URL(string: base + "openwrt-\(release)-armsr-armv8-generic-ext4-combined-efi.img.gz")!),
            checksums: URL(string: base + "sha256sums")!,
            digest: .sha256,
            unpacker: GzipToRaw(),
            fileName: "\(reference.name)-armsr-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}
