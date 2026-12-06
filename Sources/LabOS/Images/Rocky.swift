// Rocky.swift
//
// Rocky Linux GenericCloud, qcow2 (RHEL family).

import Foundation
import LabCore
import LabImages

public struct RockyCloudDisk: DownloadImageMaker {
    public let version: Int
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, aliases: [String] = []) {
        self.version = version
        self.reference = ImageReference(.disk, "rocky-\(version)")
        self.aliases = aliases
    }

    public var title: String { "Rocky Linux \(version) GenericCloud" }
    public var notes: String { "RHEL family; qcow2, converted" }

    public var artifact: Artifact {
        let base = "https://download.rockylinux.org/pub/rocky/\(version)/images/aarch64/"
        let file = "Rocky-\(version)-GenericCloud-Base.latest.aarch64.qcow2"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file + ".CHECKSUM")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "rocky-\(version)-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}

/// The Rocky Linux minimal installer ISO. "latest" always names the newest
/// point release, and the folder's checksum list includes that name.
public struct RockyMinimalISO: DownloadImageMaker {
    public let version: Int
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, aliases: [String] = []) {
        self.version = version
        self.reference = ImageReference(.iso, "rocky-\(version)")
        self.aliases = aliases
    }

    public var title: String { "Rocky Linux \(version) minimal" }
    public var notes: String { "installer; use node display" }

    public var artifact: Artifact {
        let base = "https://download.rockylinux.org/pub/rocky/\(version)/isos/aarch64/"
        return Artifact(
            source: FixedFile(URL(string: base + "Rocky-\(version)-latest-aarch64-minimal.iso")!),
            checksums: URL(string: base + "CHECKSUM")!,
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "rocky-\(version)-minimal-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
