// ImageCatalog.swift
//
// Looks image makers up by kind and name (or alias), for `vz image ls`
// and `vz image pull`. It holds whatever list it is given;
// StandardImages is the list vz ships, and the CLI passes it in.

import Foundation
import LabCore

public struct ImageCatalog: Sendable {
    public let images: [any ImageMaker]

    public init(_ images: [any ImageMaker]) {
        var seen = Set<ImageReference>()
        for image in images {
            precondition(seen.insert(image.reference).inserted, "two image makers for \(image.reference)")
        }
        self.images = images
    }

    /// The maker for a reference; the name may be an alias.
    public func image(_ reference: ImageReference) -> (any ImageMaker)? {
        images.first { $0.reference.kind == reference.kind && $0.answers(to: reference.name) }
    }

    /// Makers of one kind, or all of them, in list order.
    public func images(_ kind: ImageKind?) -> [any ImageMaker] {
        guard let kind else { return images }
        return images.filter { $0.reference.kind == kind }
    }

    /// Names and aliases of one kind, for shell completion.
    public func names(_ kind: ImageKind) -> [String] {
        images(kind).flatMap { [$0.reference.name] + $0.aliases }
    }
}

/// The images vz ships. Adding an image is one maker and one line here.
public enum StandardImages {
    public static let all: [any ImageMaker] = [
        // Cloud disks
        DebianCloudDisk(
            version: 13,
            codename: "trixie",
            variant: .genericcloud,
            name: "debian-13",
            notes: "cloud kernel, no displays",
            aliases: ["debian"]
        ),
        DebianCloudDisk(
            version: 13,
            codename: "trixie",
            variant: .generic,
            name: "debian-13-generic",
            notes: "full kernel, displays work"
        ),
        DebianCloudDisk(
            version: 12,
            codename: "bookworm",
            variant: .genericcloud,
            name: "debian-12",
            notes: "cloud kernel, no displays"
        ),
        UbuntuCloudDisk(version: "24.04", codename: "noble"),
        UbuntuCloudDisk(version: "26.04", codename: "resolute", aliases: ["ubuntu"]),
        FedoraCloudDisk(version: 44, compose: "1.7", aliases: ["fedora"]),
        AlmaLinuxCloudDisk(version: 10, aliases: ["almalinux"]),
        RockyCloudDisk(version: 10, aliases: ["rocky"]),
        CentOSStreamCloudDisk(version: 10, aliases: ["centos"]),
        OpenSUSETumbleweedCloudDisk(aliases: ["opensuse", "tumbleweed"]),
        AlpineCloudDisk(release: "3.25.0", aliases: ["alpine"]),
        OpenWrtDisk(release: "25.12.6", aliases: ["openwrt"]),
        FedoraWorkstationDisk(version: 44, compose: "1.7"),
        TalosDisk(aliases: ["talos"]),
        // Installer ISOs
        DebianNetinst(version: 13, codename: "trixie", aliases: ["debian"]),
        UbuntuInstaller(version: "26.04", edition: .desktop, aliases: ["ubuntu-desktop"]),
        UbuntuInstaller(version: "26.04", edition: .server, aliases: ["ubuntu"]),
        FedoraInstaller(version: 44, compose: "1.7", edition: .workstation, aliases: ["fedora-workstation"]),
        FedoraInstaller(version: 44, compose: "1.7", edition: .netinst, aliases: ["fedora"]),
        RockyMinimalISO(version: 10, aliases: ["rocky"]),
        AlmaLinuxMinimalISO(version: 10, aliases: ["almalinux"]),
        AlpineVirtISO(release: "3.25.0", aliases: ["alpine"]),
        KaliNetinst(),
        // macOS restore images (for platform: apple)
        MacOSImage(),
    ]
}
