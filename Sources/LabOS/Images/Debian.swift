// Debian.swift
//
// Debian publishes its arm64 cloud disks as a raw disk inside a tar.xz
// archive, and its installer as a netinst ISO whose name carries the point
// release. The node lists the unpacked file under disks.

import Foundation
import LabCore
import LabImages

/// A Debian cloud disk: cloud-init, login on hvc0.
public struct DebianCloudDisk: DownloadImageMaker {
    public enum Variant: String, Sendable {
        /// Small cloud kernel. It has no virtio_gpu driver: no display.
        case genericcloud
        /// Full kernel, so the display works too.
        case generic
    }

    public let version: Int
    public let codename: String
    public let variant: Variant
    public let reference: ImageReference
    public let notes: String
    public let aliases: [String]

    public init(version: Int, codename: String, variant: Variant, name: String, notes: String, aliases: [String] = []) {
        self.version = version
        self.codename = codename
        self.variant = variant
        self.reference = ImageReference(.disk, name)
        self.notes = notes
        self.aliases = aliases
    }

    public var title: String { "Debian \(version) \(codename) \(variant == .generic ? "generic" : "cloud")" }

    public var artifact: Artifact {
        let base = "https://cloud.debian.org/images/cloud/\(codename)/latest/"
        let stem = "debian-\(version)-\(variant.rawValue)-arm64"
        return Artifact(
            source: FixedFile(URL(string: base + stem + ".tar.xz")!),
            checksums: URL(string: base + "SHA512SUMS")!,
            digest: .sha512,
            unpacker: TarXZMember(member: "disk.raw"),
            fileName: stem + ".raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}

/// The Debian netinst ISO. The newest point release in the checksum list is
/// downloaded; the local name has no point release, so lab files keep working.
public struct DebianNetinst: DownloadImageMaker {
    public let version: Int
    public let codename: String
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, codename: String, aliases: [String] = []) {
        self.version = version
        self.codename = codename
        self.reference = ImageReference(.iso, "debian-\(version)")
        self.aliases = aliases
    }

    public var title: String { "Debian \(version) \(codename) netinst" }
    public var notes: String { "installer; use node display" }

    public var artifact: Artifact {
        let folder = URL(string: "https://cdimage.debian.org/debian-cd/current/arm64/iso-cd/")!
        return Artifact(
            source: NewestListedFile(in: folder, prefix: "debian-\(version).", suffix: "-arm64-netinst.iso"),
            checksums: folder.appendingPathComponent("SHA512SUMS"),
            digest: .sha512,
            unpacker: KeepAsIs(),
            fileName: "debian-\(version)-netinst-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
