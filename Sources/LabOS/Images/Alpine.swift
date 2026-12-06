// Alpine.swift
//
// Alpine Linux: a small cloud disk with cloud-init (qcow2) and the "virt" ISO.
// Every file has its own checksum file; the release (3.25.0) is in the name.

import Foundation
import LabCore
import LabImages

/// Alpine's cloud-init disk. Small enough for many router or client nodes.
public struct AlpineCloudDisk: DownloadImageMaker {
    public let release: String
    public let reference: ImageReference
    public let aliases: [String]

    /// `release` is the full release, for example "3.25.0".
    public init(release: String, aliases: [String] = []) {
        self.release = release
        self.reference = ImageReference(.disk, "alpine-\(alpineBranch(release))")
        self.aliases = aliases
    }

    public var title: String { "Alpine Linux \(release) cloud" }
    public var notes: String { "tiny; log in over SSH, no console prompt" }

    public var artifact: Artifact {
        let base = "https://dl-cdn.alpinelinux.org/alpine/v\(alpineBranch(release))/releases/cloud/"
        let file = "alpine-\(release)-aarch64-cloudinit-r0.qcow2"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file + ".sha512")!,
            digest: .sha512,
            unpacker: QCOW2ToRaw(),
            fileName: "alpine-\(alpineBranch(release))-cloud-arm64.raw"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.cloudDisk(path: path) }
}

/// Alpine's "virt" ISO: a slim kernel for VMs, installed with setup-alpine.
public struct AlpineVirtISO: DownloadImageMaker {
    public let release: String
    public let reference: ImageReference
    public let aliases: [String]

    public init(release: String, aliases: [String] = []) {
        self.release = release
        self.reference = ImageReference(.iso, "alpine-\(alpineBranch(release))")
        self.aliases = aliases
    }

    public var title: String { "Alpine Linux \(release) virt" }
    public var notes: String { "installer; setup-alpine on the console" }

    public var artifact: Artifact {
        let base = "https://dl-cdn.alpinelinux.org/alpine/v\(alpineBranch(release))/releases/aarch64/"
        let file = "alpine-virt-\(release)-aarch64.iso"
        return Artifact(
            source: FixedFile(URL(string: base + file)!),
            checksums: URL(string: base + file + ".sha256")!,
            digest: .sha256,
            unpacker: KeepAsIs(),
            fileName: "alpine-\(alpineBranch(release))-virt-arm64.iso"
        )
    }

    public func labFileLines(path: String) -> [String] { LabFileLines.installer(path: path) }
}

/// "3.25.0" -> "3.25"
private func alpineBranch(_ release: String) -> String {
    release.split(separator: ".").prefix(2).joined(separator: ".")
}
