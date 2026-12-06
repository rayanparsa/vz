// CentOS.swift
//
// CentOS Stream GenericCloud, qcow2: the upstream of RHEL. Each file has its
// own checksum file next to it.

import Foundation
import LabCore
import LabImages

public struct CentOSStreamCloudDisk: DownloadImageMaker {
    public let version: Int
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, aliases: [String] = []) {
        self.version = version
        self.reference = ImageReference(.disk, "centos-stream-\(version)")
        self.aliases = aliases
    }

    public var title: String { "CentOS Stream \(version) GenericCloud" }
    public var notes: String { "RHEL upstream; qcow2, converted" }

    public var artifact: Artifact {
        let base = "https://cloud.centos.org/centos/\(version)-stream/aarch64/images/"
        let file = "CentOS-Stream-GenericCloud-\(version)-latest.aarch64.qcow2"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file + ".SHA256SUM")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "centos-stream-\(version)-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}
