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
        #expect(catalog.image(ImageReference(.disk, "talos"))?.reference.name == "talos-1.14.7")
        #expect(catalog.image(ImageReference(.iso, "debian"))?.reference == ImageReference(.iso, "debian-13"))
        #expect(catalog.image(ImageReference(.iso, "fedora"))?.reference.name == "fedora-44")
        #expect(catalog.image(ImageReference(.iso, "ubuntu"))?.reference.name == "ubuntu-26.04-server")
        #expect(catalog.image(ImageReference(.disk, "centos"))?.reference.name == "centos-stream-10")
        #expect(catalog.image(ImageReference(.disk, "tumbleweed"))?.reference.name == "opensuse-tumbleweed")
        #expect(catalog.image(ImageReference(.disk, "openwrt"))?.reference.name == "openwrt-25.12")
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
        let isos = catalog.names(.iso)
        #expect(isos.prefix(2) == ["debian-13", "debian"])
        #expect(isos.contains("ubuntu-26.04-desktop") && isos.contains("kali") && isos.contains("alpine"))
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

        let openwrt = try #require(catalog.image(ImageReference(.disk, "openwrt-25.12")) as? any DownloadImageMaker)
        #expect(
            try openwrt.artifact.source.resolve(checksumList: "").name
                == "openwrt-25.12.6-armsr-armv8-generic-ext4-combined-efi.img.gz"
        )
        #expect(openwrt.artifact.unpacker is GzipToRaw)
        #expect(openwrt.fileName == "openwrt-25.12-armsr-arm64.raw")

        let alpine = try #require(catalog.image(ImageReference(.disk, "alpine")) as? any DownloadImageMaker)
        #expect(alpine.artifact.checksums.lastPathComponent == "alpine-3.25.0-aarch64-cloudinit-r0.qcow2.sha512")
        #expect(alpine.artifact.digest == .sha512)
        #expect(alpine.fileName == "alpine-3.25-cloud-arm64.raw")

        // Point releases come from the checksum list; local names have none.
        let desktop = try #require(
            catalog.image(ImageReference(.iso, "ubuntu-26.04-desktop")) as? any DownloadImageMaker
        )
        let ubuntuList = """
            c2af *ubuntu-26.04-desktop-arm64.iso
            c54d *ubuntu-26.04.1-desktop-arm64.iso
            af78 *ubuntu-26.04.1-live-server-arm64.iso
            2162 *ubuntu-26.04.1-live-server-arm64+largemem.iso
            """
        #expect(
            try desktop.artifact.source.resolve(checksumList: ubuntuList).name == "ubuntu-26.04.1-desktop-arm64.iso"
        )
        #expect(desktop.fileName == "ubuntu-26.04-desktop-arm64.iso")
        let server = try #require(catalog.image(ImageReference(.iso, "ubuntu")) as? any DownloadImageMaker)
        #expect(
            try server.artifact.source.resolve(checksumList: ubuntuList).name == "ubuntu-26.04.1-live-server-arm64.iso"
        )

        let kali = try #require(catalog.image(ImageReference(.iso, "kali")) as? any DownloadImageMaker)
        let kaliList = """
            a986  kali-linux-2026.3-installer-netinst-arm64.iso
            c4a7  kali-linux-2026.3-installer-arm64.iso
            """
        #expect(
            try kali.artifact.source.resolve(checksumList: kaliList).name
                == "kali-linux-2026.3-installer-netinst-arm64.iso"
        )

        let talos = try #require(catalog.image(ImageReference(.disk, "talos")) as? any DownloadImageMaker)
        #expect(talos.artifact.fileName == "talos-1.14.7-metal-arm64.raw")
        #expect(try talos.artifact.source.resolve(checksumList: "").name == "metal-arm64.raw.xz")
        #expect(talos.artifact.unpacker is XZToRaw)
        #expect(talos.artifact.digest == .sha256)
        #expect(talos.artifact.pinnedChecksums?.contains(TalosDisk.sha256) == true)
        #expect(talos.support == .tested)

        // macOS fetches through Virtualization, not a checksum list.
        let macos = try #require(catalog.image(ImageReference(.ipsw, "macos")))
        #expect(!(macos is any DownloadImageMaker))
        #expect(macos.support == .tested)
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

        let talos = try #require(catalog.image(ImageReference(.disk, "talos")))
        let talosLines = talos.labFileLines(path: "~/.lab-data/images/talos-1.14.7-metal-arm64.raw")
        #expect(talosLines[0] == "disks: [{ path: ~/.lab-data/images/talos-1.14.7-metal-arm64.raw, overlay: true }]")
        #expect(talosLines.joined(separator: "\n").contains("talosctl apply-config --insecure"))
        #expect(!talosLines.joined(separator: "\n").contains("image:"))
    }
}
