// AlmaLinux.swift
//
// AlmaLinux GenericCloud, qcow2 (RHEL family).

import Foundation
import LabCore
import LabImages

public struct AlmaLinuxCloudDisk: DownloadImageMaker {
    public let version: Int
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, aliases: [String] = []) {
        self.version = version
        self.reference = ImageReference(.disk, "almalinux-\(version)")
        self.aliases = aliases
    }

    public var title: String { "AlmaLinux \(version) GenericCloud" }
    public var notes: String { "RHEL family; qcow2, converted" }

    public var artifact: Artifact {
        let base = "https://repo.almalinux.org/almalinux/\(version)/cloud/aarch64/images/"
        return Artifact(
            source: FixedFile(URL(string: base + "AlmaLinux-\(version)-GenericCloud-latest.aarch64.qcow2")!),
            checksums: URL(string: base + "CHECKSUM")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "almalinux-\(version)-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}

/// The AlmaLinux minimal installer ISO, under its "latest" name.
public struct AlmaLinuxMinimalISO: DownloadImageMaker {
    public let version: Int
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, aliases: [String] = []) {
        self.version = version
        self.reference = ImageReference(.iso, "almalinux-\(version)")
        self.aliases = aliases
    }

    public var title: String { "AlmaLinux \(version) minimal" }
    public var notes: String { "installer; use node display" }

    public var artifact: Artifact {
        let base = "https://repo.almalinux.org/almalinux/\(version)/isos/aarch64/"
        return Artifact(
            source: FixedFile(URL(string: base + "AlmaLinux-\(version)-latest-aarch64-minimal.iso")!),
            checksums: URL(string: base + "CHECKSUM")!,
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "almalinux-\(version)-minimal-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
