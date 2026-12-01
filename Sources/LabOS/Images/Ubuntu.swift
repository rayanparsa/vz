// Ubuntu.swift
//
// Ubuntu publishes its arm64 cloud disk only as qcow2, converted to raw.

import Foundation
import LabCore
import LabImages

public struct UbuntuCloudDisk: DownloadImageMaker {
    public let version: String
    public let codename: String
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: String, codename: String, aliases: [String] = []) {
        self.version = version
        self.codename = codename
        self.reference = ImageReference(.disk, "ubuntu-\(version)")
        self.aliases = aliases
    }

    public var title: String { "Ubuntu \(version) LTS \(codename)" }
    public var notes: String { "qcow2, converted to raw" }

    public var artifact: Artifact {
        let base = "https://cloud-images.ubuntu.com/\(codename)/current/"
        return Artifact(
            source: FixedFile(URL(string: base + "\(codename)-server-cloudimg-arm64.img")!),
            checksums: URL(string: base + "SHA256SUMS")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "ubuntu-\(version)-server-cloudimg-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}
