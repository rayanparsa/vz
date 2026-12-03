// ImageTests.swift
//
// The image catalog and what each image maker fetches and prints. Nothing is
// downloaded: only the makers' descriptions are inspected.

import Foundation
import LabCore
import LabImages
import Testing

@testable import LabOS

@Suite struct ImageCatalogTests {
    let catalog = ImageCatalog(StandardImages.all)

    @Test func namesAndAliases() throws {
        #expect(catalog.image(ImageReference(.disk, "debian"))?.reference.name == "debian-13")
        #expect(catalog.image(ImageReference(.disk, "ubuntu"))?.reference.name == "ubuntu-26.04")
        #expect(catalog.image(ImageReference(.disk, "fedora"))?.reference.name == "fedora-44")
        #expect(catalog.image(ImageReference(.iso, "debian"))?.reference == ImageReference(.iso, "debian-13"))
        #expect(catalog.image(ImageReference(.iso, "fedora")) == nil)
        #expect(catalog.image(ImageReference(.disk, "gentoo")) == nil)
        #expect(catalog.image(ImageReference(.ipsw, "macos"))?.fileName == "macos-arm64.ipsw")

        // Names and aliases never collide within a kind.
        for kind in ImageKind.allCases {
            let names = catalog.names(kind)
            #expect(Set(names).count == names.count)
        }
    }

    @Test func completionNames() {
        let disks = catalog.names(.disk)
        #expect(disks.contains("debian-13") && disks.contains("debian") && disks.contains("ubuntu"))
        #expect(catalog.names(.iso) == ["debian-13", "debian"])
        #expect(catalog.names(.ipsw).contains("macos"))
    }

    @Test func whatEachImageFetches() throws {
        let debian = try #require(catalog.image(ImageReference(.disk, "debian-13")) as? any DownloadImageMaker)
        #expect(debian.artifact.fileName == "debian-13-genericcloud-arm64.raw")
        #expect(try debian.artifact.source.resolve(checksumList: "").name == "debian-13-genericcloud-arm64.tar.xz")
        #expect(debian.artifact.unpacker is TarXZMember)
        #expect(debian.artifact.digest == .sha512)
        #expect(debian.support == .tested)
        #expect(debian.fileName == debian.artifact.fileName)

        let ubuntu = try #require(catalog.image(ImageReference(.disk, "ubuntu-24.04")) as? any DownloadImageMaker)
        #expect(try ubuntu.artifact.source.resolve(checksumList: "").name == "noble-server-cloudimg-arm64.img")
        #expect(ubuntu.artifact.unpacker is QCOW2ToRaw)

        let netinst = try #require(catalog.image(ImageReference(.iso, "debian-13")) as? any DownloadImageMaker)
        #expect(netinst.artifact.source is NewestListedFile)
        #expect(netinst.artifact.unpacker is KeepAsIs)
        #expect(netinst.artifact.fileName == "debian-13-netinst-arm64.iso")

        // macOS fetches through Virtualization, not a checksum list.
        let macos = try #require(catalog.image(ImageReference(.ipsw, "macos")))
        #expect(!(macos is any DownloadImageMaker))
        #expect(macos.support != .tested)
    }

    @Test func labFileLinesNameTheFile() throws {
        let disk = try #require(catalog.image(ImageReference(.disk, "debian-13")))
        #expect(disk.labFileLines(path: "x.raw") == ["disks: [{ path: x.raw, overlay: true }]"])

        let netinst = try #require(catalog.image(ImageReference(.iso, "debian-13")))
        let lines = netinst.labFileLines(path: "~/.lab-data/images/debian-13-netinst-arm64.iso")
        #expect(lines[0].contains("bus: usb"))
        #expect(lines[0].contains("~/.lab-data/images/debian-13-netinst-arm64.iso"))

        // macOS: the apple platform, the IPSW in disks, and a disk to install onto.
        let macos = try #require(catalog.image(ImageReference(.ipsw, "macos")))
        let pasted = macos.labFileLines(path: "~/.lab-data/images/macos-arm64.ipsw").joined(separator: "\n")
        #expect(pasted.contains("platform: apple"))
        #expect(pasted.contains("{ path: ~/.lab-data/images/macos-arm64.ipsw }"))
        #expect(pasted.contains("size: 80GiB"))
        #expect(!pasted.contains("macos:"))
        #expect(!pasted.contains("image:"))
    }
}
