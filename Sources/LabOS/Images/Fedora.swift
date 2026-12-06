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

/// Fedora Workstation as a ready disk: GNOME preinstalled, raw compressed with
/// xz. No cloud-init: GNOME Initial Setup creates the user on the display.
public struct FedoraWorkstationDisk: DownloadImageMaker {
    public let version: Int
    public let compose: String
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, compose: String, aliases: [String] = []) {
        self.version = version
        self.compose = compose
        self.reference = ImageReference(.disk, "fedora-\(version)-workstation")
        self.aliases = aliases
    }

    public var title: String { "Fedora \(version) Workstation" }
    public var notes: String { "GNOME preinstalled; set up on the display" }

    public var artifact: Artifact {
        let base = "https://download.fedoraproject.org/pub/fedora/linux/releases/\(version)/Workstation/aarch64/images/"
        return Artifact(
            source: FixedFile(URL(string: base + "Fedora-Workstation-Disk-\(version)-\(compose).aarch64.raw.xz")!),
            checksums: URL(string: base + "Fedora-Workstation-\(version)-\(compose)-aarch64-CHECKSUM")!,
            digest: .sha256,
            unpacker: XZToRaw(),
            fileName: "fedora-\(version)-workstation-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}

/// Fedora's installer ISOs: the Workstation live ISO or the Everything netinst.
public struct FedoraInstaller: DownloadImageMaker {
    public enum Edition: Sendable {
        case workstation
        case netinst
    }

    public let version: Int
    public let compose: String
    public let edition: Edition
    public let reference: ImageReference
    public let aliases: [String]

    public init(version: Int, compose: String, edition: Edition, aliases: [String] = []) {
        self.version = version
        self.compose = compose
        self.edition = edition
        self.reference = ImageReference(
            .iso,
            edition == .workstation ? "fedora-\(version)-workstation" : "fedora-\(version)"
        )
        self.aliases = aliases
    }

    public var title: String {
        edition == .workstation ? "Fedora \(version) Workstation Live" : "Fedora \(version) netinst"
    }
    public var notes: String { "installer; use node display" }

    public var artifact: Artifact {
        let product = edition == .workstation ? "Workstation" : "Everything"
        let base = "https://download.fedoraproject.org/pub/fedora/linux/releases/\(version)/\(product)/aarch64/iso/"
        let file =
            edition == .workstation
            ? "Fedora-Workstation-Live-\(version)-\(compose).aarch64.iso"
            : "Fedora-Everything-netinst-aarch64-\(version)-\(compose).iso"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + "Fedora-\(product)-\(version)-\(compose)-aarch64-CHECKSUM")!,
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "\(reference.name)-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}
