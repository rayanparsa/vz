// GenericPlatform.swift
//
// The default platform: Apple's generic Arm machine with UEFI firmware. It
// boots whatever the node's disks hold (a pulled Linux image, an installer
// ISO, a disk you built) with the virtio serial console, the lab file's
// displays, and the `init` seed for cloud-init. Which OS is on the disk does
// not matter here; preparing images is the image makers' job.

import Foundation
import LabCore
import LabRuntime

public struct GenericPlatform: Platform {
    public init() {}

    public var name: String { Node.defaultPlatform }

    /// The UEFI variable store; its absence means a fresh boot order.
    public var resetFileNames: Set<String> { ["efi-vars.fd"] }

    public func validate(_ node: Node, at path: String, in lab: LoadedLab) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        for (index, disk) in node.disks.enumerated() {
            let file = disk.path ?? disk.storage.flatMap { lab.lab.storages[$0]?.path }
            if let file, Disk.Format(path: file) == .ipsw {
                issues.append(
                    ValidationIssue(
                        .error,
                        "\(path).disks[\(index)]",
                        "a .ipsw restore image installs macOS; it needs platform: apple"
                    )
                )
            }
        }
        return issues
    }

    public func plan(for node: Node, in lab: LoadedLab) throws -> MachinePlan {
        GenericUEFI.plan(for: node, console: GenericUEFI.serialConsole(for: node))
    }
}

/// The generic machine's parts. A building block, so a future platform that
/// is the same machine with another console can reuse it.
@MainActor
public enum GenericUEFI {
    public static func plan(for node: Node, console: any ConsolePart) -> MachinePlan {
        MachinePlan(
            firmware: [
                GenericArmPlatform(nestedVirtualization: node.nestedVirtualization),
                EFIBoot(secureBoot: node.secureBoot),
            ],
            console: console,
            display: display(for: node),
            setup: node.`init`.map { [NoCloudSeed(path: $0)] } ?? []
        )
    }

    /// The lab file's displays; `displays: []` means none.
    public static func display(for node: Node) -> any DisplayPart {
        guard !node.displays.isEmpty else {
            return NoDisplay(
                reason: "the lab file says displays: []. Remove that line, or list a display, then restart the lab."
            )
        }
        return VirtioGraphicsDisplay(node.displays)
    }

    /// The virtio serial console (hvc0 in Linux), with the lab file's consoleLog.
    public static func serialConsole(for node: Node) -> any ConsolePart {
        VirtioSerialConsole(logging: node.consoleLog)
    }
}
