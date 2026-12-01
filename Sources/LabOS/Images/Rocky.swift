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
