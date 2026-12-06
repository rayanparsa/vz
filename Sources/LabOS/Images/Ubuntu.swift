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

/// Ubuntu's installer ISOs: the desktop (GNOME, the graphical installer) or the
/// live server (subiquity). The newest point release in the checksum list is
/// downloaded; the local name has no point release.
public struct UbuntuInstaller: DownloadImageMaker {
    public enum Edition: String, Sendable {
        case desktop
        case server = "live-server"
    }

    public let version: String
    public let edition: Edition
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: String, edition: Edition, aliases: [String] = []) {
        self.version = version
        self.edition = edition
        self.reference = ImageReference(.iso, "ubuntu-\(version)-\(edition == .desktop ? "desktop" : "server")")
        self.aliases = aliases
    }

    public var title: String { "Ubuntu \(version) LTS \(edition == .desktop ? "Desktop" : "Server")" }
    public var notes: String {
        edition == .desktop ? "GNOME installer; use node display" : "installer; use node display"
    }

    public var artifact: Artifact {
        let folder = URL(string: "https://cdimage.ubuntu.com/ubuntu/releases/\(version)/release/")!
        return Artifact(
            source: NewestListedFile(in: folder, prefix: "ubuntu-\(version)", suffix: "-\(edition.rawValue)-arm64.iso"),
            checksums: folder.appendingPathComponent("SHA256SUMS"),
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "\(reference.name)-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
