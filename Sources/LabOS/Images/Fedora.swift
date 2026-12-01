// Fedora.swift
//
// Fedora Cloud Base, qcow2. The file name carries the exact compose
// (44-1.7), so a new release means a new compose here.

import Foundation
import LabCore
import LabImages

public struct FedoraCloudDisk: DownloadImageMaker {
    public let version: Int
    public let compose: String
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, compose: String, aliases: [String] = []) {
        self.version = version
        self.compose = compose
        self.reference = ImageReference(.disk, "fedora-\(version)")
        self.aliases = aliases
    }

    public var title: String { "Fedora \(version) Cloud" }
    public var notes: String { "qcow2, converted to raw" }

    public var artifact: Artifact {
        let base = "https://download.fedoraproject.org/pub/fedora/linux/releases/\(version)/Cloud/aarch64/images/"
        return Artifact(
            source: FixedFile(URL(string: base + "Fedora-Cloud-Base-Generic-\(version)-\(compose).aarch64.qcow2")!),
            checksums: URL(string: base + "Fedora-Cloud-\(version)-\(compose)-aarch64-CHECKSUM")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "fedora-\(version)-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}
