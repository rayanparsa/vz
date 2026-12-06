// OpenSUSE.swift
//
// openSUSE Tumbleweed Minimal-VM, Cloud flavor (cloud-init), qcow2. Tumbleweed
// is rolling: the same file name always holds the current snapshot.

import Foundation
import LabCore
import LabImages

public struct OpenSUSETumbleweedCloudDisk: DownloadImageMaker {
    public let reference = ImageReference(.disk, "opensuse-tumbleweed")
    public let aliases: [String]

    public init(aliases: [String] = []) {
        self.aliases = aliases
    }

    public var title: String { "openSUSE Tumbleweed Minimal-VM" }
    public var notes: String { "rolling; qcow2, converted" }

    public var artifact: Artifact {
        let base = "https://download.opensuse.org/ports/aarch64/tumbleweed/appliances/"
        let file = "openSUSE-Tumbleweed-Minimal-VM.aarch64-Cloud.qcow2"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file + ".sha256")!,
            digest: .sha256,
            unpacker: QCOW2ToRaw(),
            fileName: "opensuse-tumbleweed-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}
