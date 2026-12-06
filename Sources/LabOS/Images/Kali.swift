// Kali.swift
//
// Kali Linux netinst, rolling. Release names (2026.3) change each quarter, so the
// newest file in the checksum list is used and the local name has no release.

import Foundation
import LabCore
import LabImages

public struct KaliNetinst: DownloadImageMaker {
    public let reference = ImageReference(.iso, "kali")
    public let aliases: [String] = []

    public init() {}

    public var title: String { "Kali Linux netinst" }
    public var notes: String { "installer; use node display" }

    public var artifact: Artifact {
        let folder = URL(string: "https://cdimage.kali.org/current/")!
        return Artifact(
            source: NewestListedFile(in: folder, prefix: "kali-linux-", suffix: "-installer-netinst-arm64.iso"),
            checksums: folder.appendingPathComponent("SHA256SUMS"),
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "kali-netinst-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
